// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import coil3.ImageLoader
import coil3.disk.DiskCache
import coil3.disk.directory
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import coil3.request.crossfade
import earth.exponential.android.core.AppConfig
import earth.exponential.android.core.AppError
import earth.exponential.android.core.BuildInfo
import earth.exponential.android.data.AppDatabase
import earth.exponential.android.data.AppMode
import earth.exponential.android.data.BookmarkEntity
import earth.exponential.android.data.Capabilities
import earth.exponential.android.data.DraftEntity
import earth.exponential.android.data.EditorService
import earth.exponential.android.data.FieldInput
import earth.exponential.android.data.GraphQLDocuments
import earth.exponential.android.data.HttpCache
import earth.exponential.android.data.SecretStore
import earth.exponential.android.data.SessionManager
import earth.exponential.android.data.SettingsStore
import earth.exponential.android.data.Site
import earth.exponential.android.data.SiteApi
import earth.exponential.android.data.SiteStore
import earth.exponential.android.data.Upload
import earth.exponential.android.data.UploadEntity
import earth.exponential.android.core.AppJson
import earth.exponential.android.core.get
import earth.exponential.android.core.str
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.JsonObject
import okhttp3.OkHttpClient
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

/** The app's objects, made once per process. */
class AppContainer(val context: Context, val config: AppConfig, val buildInfo: BuildInfo, inMemoryDb: Boolean = false) {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    val db = AppDatabase.create(context, inMemoryDb)
    val settings = SettingsStore(context)
    val sites = SiteStore(context, config)
    val secrets = SecretStore(context)
    val documents = GraphQLDocuments(
        context.assets.list("graphql").orEmpty().sorted().joinToString("\n") { name ->
            context.assets.open("graphql/$name").bufferedReader().use { it.readText() }
        },
    )

    val baseHttp: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .writeTimeout(120, TimeUnit.SECONDS)
        .addNetworkInterceptor { chain ->
            chain.proceed(chain.request().newBuilder().header("User-Agent", "ExponentialAndroid/${buildInfo.version}").build())
        }
        .build()

    val sessions = SessionManager(secrets, baseHttp, config.oauthRedirectUri)

    /** Images: 150 MB of the offline limit (spec 8), pinned images in the HTTP cache. */
    val httpCache = HttpCache(File(context.filesDir, "offline"), db.cache(), { settings.settings.value.offlineLimitMb * 1024L * 1024L })

    /** Images; with data saver on, nothing new is loaded on a metered network (S1), stored images still show. */
    val imageHttp: OkHttpClient = baseHttp.newBuilder()
        .addInterceptor(httpCache.interceptor("images", { "anonymous" }, isImage = true))
        .addInterceptor { chain ->
            if (settings.settings.value.dataSaver && !unmeteredState.value) throw java.io.IOException("data saver")
            chain.proceed(chain.request())
        }
        .build()

    val imageLoader: ImageLoader = ImageLoader.Builder(context)
        .components { add(OkHttpNetworkFetcherFactory(callFactory = { imageHttp })) }
        .diskCache { DiskCache.Builder().directory(context.cacheDir.resolve("images")).maxSizeBytes(150L * 1024 * 1024).build() }
        .crossfade(true)
        .build()

    val offline = earth.exponential.android.data.Offline(db.cache(), imageHttp, config.media.imageAlias)

    private val apis = ConcurrentHashMap<String, SiteApi>()

    fun api(site: Site): SiteApi = apis.getOrPut(site.id + "|" + site.baseUrl + "|" + site.siteaccess) {
        SiteApi(site, baseHttp, httpCache, sessions, documents, "${config.media.thumbnailAlias},${config.media.imageAlias}")
    }

    fun editor(site: Site) = EditorService(api(site).graphQL)

    // --- Connectivity ----------------------------------------------------------------------------------------------

    private val onlineState = MutableStateFlow(true)
    val online: StateFlow<Boolean> = onlineState.asStateFlow()
    private val unmeteredState = MutableStateFlow(true)
    val unmetered: StateFlow<Boolean> = unmeteredState.asStateFlow()

    private fun watchNetwork() {
        val cm = context.getSystemService(ConnectivityManager::class.java) ?: return
        fun update() {
            val caps = cm.getNetworkCapabilities(cm.activeNetwork)
            onlineState.value = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
            unmeteredState.value = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) == true
        }
        update()
        runCatching {
            cm.registerNetworkCallback(NetworkRequest.Builder().build(), object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) = update()
                override fun onLost(network: Network) = update()
                override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) = update()
            })
        }
    }

    // --- Current site, capabilities and mode (spec 2, 15) ------------------------------------------------------------

    private val capsState = MutableStateFlow<Map<String, Capabilities>>(emptyMap())
    val capabilities: StateFlow<Map<String, Capabilities>> = capsState.asStateFlow()
    private val discovering = Mutex()

    val currentSite: Site? get() = sites.current

    suspend fun discover(site: Site, force: Boolean = false): Capabilities? = discovering.withLock {
        val known = capsState.value[site.id]
        if (!force && known != null && System.currentTimeMillis() - known.discoveredAt < 30 * 60_000) return known
        val api = api(site)
        return try {
            val caps = Capabilities.discover(api.graphQL, api.operations, System.currentTimeMillis())
            if (caps.signedIn) sessions.rememberUser(site.id, caps.userId, caps.userName)
            capsState.value = capsState.value + (site.id to caps)
            caps
        } catch (e: AppError) {
            known
        }
    }

    fun modes(siteId: String): List<AppMode> = (capsState.value[siteId] ?: Capabilities()).modes(config.modes)

    // --- Bookmarks (R5) ------------------------------------------------------------------------------------------------

    suspend fun toggleBookmark(site: Site, contentId: Int, locationId: Int?, name: String, classIdentifier: String, on: Boolean) {
        val api = api(site)
        val caps = capsState.value[site.id]
        if (on) {
            var serverId: String? = null
            if (caps?.has("bookmarks") == true && caps.signedIn && locationId != null) {
                serverId = runCatching { api.bookmarks.add(locationId)["id"].let { it.str ?: it?.toString() } }.getOrNull()
            }
            db.bookmarks().put(BookmarkEntity(site.id, contentId, locationId, name, classIdentifier, System.currentTimeMillis(), serverId))
        } else {
            val existing = db.bookmarks().all(site.id).firstOrNull { it.contentId == contentId }
            if (existing?.serverId != null && caps?.has("bookmarks") == true) runCatching { api.bookmarks.remove(existing.serverId) }
            db.bookmarks().remove(site.id, contentId)
        }
    }

    // --- Queues: pending saves and uploads (spec 8) ----------------------------------------------------------------------

    private val queueLock = Mutex()

    fun processQueues() {
        scope.launch {
            if (!online.value) return@launch
            queueLock.withLock {
                runCatching { sendPendingSaves() }
                runCatching { sendUploads() }
            }
        }
    }

    private suspend fun sendPendingSaves() {
        for (draft in db.drafts().pending()) {
            val site = sites.sites.value.firstOrNull { it.id == draft.siteId } ?: continue
            if (!sessions.isSignedIn(site.id)) continue
            val values = runCatching { AppJson.parseToJsonElement(draft.formJson) as JsonObject }.getOrNull() ?: continue
            val fields = values.mapNotNull { (k, v) ->
                val value = v["value"].str ?: return@mapNotNull null
                FieldInput(k, value, v["format"].str)
            }
            val editor = editor(site)
            try {
                val result = when {
                    draft.contentId == null && draft.parentLocationId != null ->
                        editor.create(draft.parentLocationId, draft.classIdentifier, fields, draft.language, draft.remoteId ?: "app-${draft.localId}", false)
                    draft.contentId != null -> editor.update(draft.contentId, fields, draft.language, false)
                    else -> continue
                }
                db.drafts().remove(draft.siteId, draft.localId)
                val id = result.contentId ?: draft.contentId ?: continue
                db.drafts().put(draft.copy(localId = id.toString(), contentId = id, version = result.version, pendingSave = false, modified = System.currentTimeMillis()))
            } catch (e: AppError.Offline) {
                return
            } catch (e: AppError) {
                db.drafts().put(draft.copy(pendingSave = false))
            }
        }
    }

    /** Backoff of spec 8: 5 s, 30 s, 2 min, 10 min; then manual. */
    private val backoff = listOf(5_000L, 30_000L, 120_000L, 600_000L)

    private suspend fun sendUploads() {
        for (job in db.uploads().due(System.currentTimeMillis())) {
            val site = sites.sites.value.firstOrNull { it.id == job.siteId } ?: continue
            db.uploads().put(job.copy(state = "sending"))
            try {
                val bytes = context.contentResolver.openInputStream(android.net.Uri.parse(job.uri))?.use { it.readBytes() }
                    ?: throw AppError.NotFound
                val result = editor(site).uploadImage(Upload(bytes, job.fileName, job.mimeType), job.parentLocationId, job.name, job.alt, job.language)
                db.uploads().put(job.copy(state = "done", contentId = result.contentId, error = null))
            } catch (e: Throwable) {
                val err = AppError.from(e)
                val attempts = job.attempts + 1
                val manual = attempts > backoff.size || (err !is AppError.Offline && err !is AppError.Server)
                db.uploads().put(job.copy(
                    state = if (manual) "failed" else "queued", attempts = attempts,
                    nextAttemptAt = System.currentTimeMillis() + backoff.getOrElse(attempts - 1) { backoff.last() },
                    error = err.javaClass.simpleName,
                ))
            }
        }
    }

    fun queueUpload(job: UploadEntity) {
        scope.launch { db.uploads().put(job); processQueues() }
    }

    fun retryUpload(job: UploadEntity) {
        scope.launch { db.uploads().put(job.copy(state = "queued", nextAttemptAt = 0)); processQueues() }
    }

    suspend fun saveDraftLocally(draft: DraftEntity) = db.drafts().put(draft)

    // --- Start ---------------------------------------------------------------------------------------------------------

    fun start() {
        watchNetwork()
        scope.launch {
            combine(online, sessions.revision) { o, _ -> o }.distinctUntilChanged().collect { if (it) processQueues() }
        }
        scope.launch {
            while (true) {
                delay(5_000)
                processQueues()
                delay(25_000)
            }
        }
    }
}
