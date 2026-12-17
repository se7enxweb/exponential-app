// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.data

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import earth.exponential.android.core.AppConfig
import earth.exponential.android.core.AppJson
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer

/** spec 5.3 Site; spec 7. */
@Serializable
data class Site(
    val id: String,
    val name: String,
    val baseUrl: String,
    val siteaccess: String? = null,
    val clientId: String = "exponential-app",
    val fromConfig: Boolean = false,
) {
    val apiUrl: String get() = baseUrl.trimEnd('/') + "/api/content/v1"
    val graphqlUrl: String get() = baseUrl.trimEnd('/') + "/api/graphql"
    val tokenUrl: String get() = baseUrl.trimEnd('/') + "/api/auth/v1/oauth/token"
    fun operationUrl(path: String): String = apiUrl + "/" + path.trimStart('/')
    val host: String get() = baseUrl.removePrefix("https://").removePrefix("http://").substringBefore('/')
}

/** spec 5.3 Session: the tokens of one site, only in the secure store. */
@Serializable
data class Session(
    val siteId: String,
    val accessToken: String,
    val refreshToken: String? = null,
    val expiresAt: Long = 0,
    val userId: Int? = null,
    val userName: String? = null,
    val apiKey: Boolean = false,
)

/** Where sessions live; the app uses [SecretStore], tests an in-memory map. */
interface SessionStore {
    fun session(siteId: String): Session?
    fun save(session: Session)
    fun remove(siteId: String)
}

/**
 * Tokens and API keys (spec 6, 16): Android Keystore-backed EncryptedSharedPreferences. Never logged, never
 * backed up (data_extraction_rules exclude this file).
 */
class SecretStore(context: Context) : SessionStore {
    private val prefs: SharedPreferences = run {
        val key = MasterKey.Builder(context).setKeyScheme(MasterKey.KeyScheme.AES256_GCM).build()
        @Suppress("DEPRECATION")
        EncryptedSharedPreferences.create(
            context, "exp_secrets", key,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
    }

    override fun session(siteId: String): Session? = prefs.getString("session.$siteId", null)?.let {
        runCatching { AppJson.decodeFromString(Session.serializer(), it) }.getOrNull()
    }

    override fun save(session: Session) {
        prefs.edit().putString("session.${session.siteId}", AppJson.encodeToString(Session.serializer(), session)).apply()
    }

    override fun remove(siteId: String) {
        prefs.edit().remove("session.$siteId").apply()
    }
}

enum class ThemeMode { System, Light, Dark }

/** S1 settings, plain preferences (no secrets). */
data class Settings(
    val theme: ThemeMode = ThemeMode.System,
    val highContrast: Boolean = false,
    val dynamicColor: Boolean = true,
    val language: String = "",
    val textScale: Float = 1f,
    val offlineLimitMb: Int = 200,
    val dataSaver: Boolean = false,
    val refreshPinnedOnWifiOnly: Boolean = true,
)

class SettingsStore(context: Context) {
    private val prefs = context.getSharedPreferences("exp_settings", Context.MODE_PRIVATE)
    private val state = MutableStateFlow(read())
    val settings: StateFlow<Settings> = state.asStateFlow()

    private fun read() = Settings(
        theme = runCatching { ThemeMode.valueOf(prefs.getString("theme", "System")!!) }.getOrDefault(ThemeMode.System),
        highContrast = prefs.getBoolean("highContrast", false),
        dynamicColor = prefs.getBoolean("dynamicColor", true),
        language = prefs.getString("language", "") ?: "",
        textScale = prefs.getFloat("textScale", 1f).coerceIn(0.85f, 2f),
        offlineLimitMb = prefs.getInt("offlineLimitMb", 200).coerceIn(50, 2048),
        dataSaver = prefs.getBoolean("dataSaver", false),
        refreshPinnedOnWifiOnly = prefs.getBoolean("refreshPinnedOnWifiOnly", true),
    )

    fun update(change: (Settings) -> Settings) {
        val s = change(state.value)
        prefs.edit()
            .putString("theme", s.theme.name)
            .putBoolean("highContrast", s.highContrast)
            .putBoolean("dynamicColor", s.dynamicColor)
            .putString("language", s.language)
            .putFloat("textScale", s.textScale.coerceIn(0.85f, 2f))
            .putInt("offlineLimitMb", s.offlineLimitMb.coerceIn(50, 2048))
            .putBoolean("dataSaver", s.dataSaver)
            .putBoolean("refreshPinnedOnWifiOnly", s.refreshPinnedOnWifiOnly)
            .apply()
        state.value = s
    }

    companion object {
        /** The language chosen in S1, read before the activity has its resources. */
        fun language(context: Context): String =
            context.getSharedPreferences("exp_settings", Context.MODE_PRIVATE).getString("language", "") ?: ""
    }
}

/** The sites of spec 7: seeded from the configuration; user sites only when `sites.allowUserSites`. */
class SiteStore(context: Context, private val config: AppConfig) {
    private val prefs = context.getSharedPreferences("exp_sites", Context.MODE_PRIVATE)
    private val state = MutableStateFlow(read())
    val sites: StateFlow<List<Site>> = state.asStateFlow()
    private val currentState = MutableStateFlow(prefs.getString("current", null) ?: defaultId())
    val currentId: StateFlow<String?> = currentState.asStateFlow()

    val allowUserSites: Boolean get() = config.sites.allowUserSites

    private fun configSites() = config.sites.list.map {
        Site(it.id, it.name, it.baseUrl, it.siteaccess, it.oauth?.clientId ?: "exponential-app", fromConfig = true)
    }

    private fun read(): List<Site> {
        if (!config.sites.allowUserSites) return configSites()
        val stored = prefs.getString("list", null)?.let {
            runCatching { AppJson.decodeFromString(ListSerializer(Site.serializer()), it) }.getOrNull()
        }
        return stored ?: configSites()
    }

    private fun defaultId(): String? = prefs.getString("default", null) ?: config.sites.default ?: state.value.firstOrNull()?.id

    private fun write(list: List<Site>) {
        prefs.edit().putString("list", AppJson.encodeToString(ListSerializer(Site.serializer()), list)).apply()
        state.value = list
        if (list.none { it.id == currentState.value }) select(list.firstOrNull()?.id)
    }

    val current: Site? get() = state.value.firstOrNull { it.id == currentState.value } ?: state.value.firstOrNull()

    fun select(id: String?) {
        prefs.edit().putString("current", id).apply()
        currentState.value = id
    }

    fun add(site: Site): Site {
        val unique = generateSequence(site.id) { it + "-2" }.first { id -> state.value.none { it.id == id } }
        val s = site.copy(id = unique)
        write(state.value + s)
        return s
    }

    fun remove(id: String) = write(state.value.filterNot { it.id == id })

    fun move(id: String, delta: Int) {
        val list = state.value.toMutableList()
        val i = list.indexOfFirst { it.id == id }
        val j = i + delta
        if (i < 0 || j !in list.indices) return
        list.add(j, list.removeAt(i))
        write(list)
    }

    fun setDefault(id: String) {
        prefs.edit().putString("default", id).apply()
    }

    val defaultSiteId: String? get() = defaultId()

    /** Last used mode per site (spec 2). */
    fun lastMode(siteId: String): String? = prefs.getString("mode.$siteId", null)
    fun setLastMode(siteId: String, mode: String) = prefs.edit().putString("mode.$siteId", mode).apply()

    /** Recent searches, max 20 per site (spec R4). */
    fun recentSearches(siteId: String): List<String> =
        prefs.getString("recent.$siteId", null)?.split('\n')?.filter { it.isNotBlank() }.orEmpty()

    fun addRecentSearch(siteId: String, q: String) {
        val list = (listOf(q.trim()) + recentSearches(siteId).filterNot { it.equals(q.trim(), true) }).take(20)
        prefs.edit().putString("recent.$siteId", list.joinToString("\n")).apply()
    }

    fun clearRecentSearches(siteId: String) = prefs.edit().remove("recent.$siteId").apply()

    /** The folder E4 used last. */
    fun lastMediaFolder(siteId: String): Int? = prefs.getInt("media.$siteId", -1).takeIf { it > 0 }
    fun setLastMediaFolder(siteId: String, id: Int) = prefs.edit().putInt("media.$siteId", id).apply()

    /** The parents E2 used recently. */
    fun recentParents(siteId: String): List<Pair<Int, String>> =
        prefs.getString("parents.$siteId", null)?.split('\n')?.mapNotNull { l ->
            val i = l.indexOf('\t'); if (i < 0) null else l.substring(0, i).toIntOrNull()?.let { it to l.substring(i + 1) }
        }.orEmpty()

    fun addRecentParent(siteId: String, id: Int, name: String) {
        val list = (listOf(id to name) + recentParents(siteId).filterNot { it.first == id }).take(8)
        prefs.edit().putString("parents.$siteId", list.joinToString("\n") { "${it.first}\t${it.second}" }).apply()
    }
}
