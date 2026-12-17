// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.data

import earth.exponential.android.core.AppError
import earth.exponential.client.ExponentialClient
import earth.exponential.client.apis.ContentApi
import earth.exponential.client.models.Content
import earth.exponential.client.models.ContentClass
import earth.exponential.client.models.ContentClassList
import earth.exponential.client.models.ContentPage
import earth.exponential.client.models.Version
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import okhttp3.OkHttpClient

/** An answer with its age (spec 8: stale-while-revalidate). */
data class Loaded<T>(
    val value: T?,
    val fetchedAt: Long? = null,
    val fromCache: Boolean = false,
    val offline: Boolean = false,
    val refreshing: Boolean = false,
    val error: AppError? = null,
)

/**
 * Everything the app talks to on one site: the core contract through the Kotlin client
 * (earth.exponential:exponentialcms-client) for reads, GraphQL for writes, the feature sets as plain HTTP. All of it
 * through one OkHttp client with the ETag cache and the bearer.
 */
class SiteApi(
    val site: Site,
    base: OkHttpClient,
    cache: HttpCache,
    val sessions: SessionManager,
    documents: GraphQLDocuments,
    private val imageAliases: String,
) {
    val http: OkHttpClient = base.newBuilder()
        .addInterceptor(cache.interceptor(site.id, { sessions.userKey(site.id) }))
        .addInterceptor(sessions.interceptor(site))
        .build()

    val client = ExponentialClient(site.apiUrl, http)
    val graphQL = GraphQLClient(site, http, documents)
    val operations = OperationsClient(site, http)
    val admin = AdminService(operations)
    val editorial = EditorialService(operations)
    val bookmarks = BookmarkService(operations)
    val search = SearchExtras(operations)
    val account = AccountService(operations)

    private suspend fun <T> call(block: suspend () -> T): T = try {
        block()
    } catch (e: Throwable) {
        throw AppError.from(e)
    }

    suspend fun version(): Version = call { client.version() }
    suspend fun location(id: Int, lang: String? = null): Content = call { client.location(id, lang, imageAliases) }
    suspend fun content(id: Int, lang: String? = null): Content = call { client.content(id, lang, imageAliases) }
    suspend fun resolve(path: String, lang: String? = null): Content = call { client.resolve(path, lang, imageAliases) }
    suspend fun children(id: Int, offset: Int = 0, limit: Int = 25, sort: ContentApi.SortListChildren? = null, order: ContentApi.OrderListChildren? = null, classes: String? = null): ContentPage =
        call { client.children(id, null, imageAliases, limit, offset, null, sort, order, classes, null) }
    suspend fun searchContent(q: String, classes: String?, offset: Int = 0, limit: Int = 25): ContentPage =
        call { client.search(q, classes, null, null, imageAliases, limit, offset, null) }
    suspend fun classes(): ContentClassList = call { client.contentClasses() }
    suspend fun contentClass(identifier: String): ContentClass = call { client.contentClass(identifier) }

    /**
     * Stale-while-revalidate (spec 8): the stored answer first (no network), then the fresh one. Offline, the stored
     * answer stays with offline = true; with nothing stored the error is emitted.
     */
    fun <T> load(block: suspend SiteApi.() -> T): Flow<Loaded<T>> = flow {
        val local = CacheCall(CacheCall.Mode.CacheOnly)
        val cached = runCatching { withCache(local) { block() } }.getOrNull()
        if (cached != null) emit(Loaded(cached, local.fetchedAt, fromCache = true, refreshing = true))
        val net = CacheCall(CacheCall.Mode.Network)
        try {
            val fresh = withCache(net) { block() }
            emit(Loaded(fresh, net.fetchedAt ?: System.currentTimeMillis(), fromCache = net.fromCache, offline = net.offline))
        } catch (e: Throwable) {
            val error = AppError.from(e)
            if (cached != null) emit(Loaded(cached, local.fetchedAt, fromCache = true, offline = error is AppError.Offline, error = error.takeIf { it !is AppError.Offline }))
            else emit(Loaded<T>(null, error = error))
        }
    }

    /** A fetch that stores what it reads as pinned (R3 "Save offline"). */
    suspend fun <T> pinned(block: suspend SiteApi.() -> T): T = withCache(CacheCall(CacheCall.Mode.Network, pin = true)) { block() }
}
