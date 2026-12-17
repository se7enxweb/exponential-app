// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.data

import earth.exponential.android.core.AppJson
import earth.exponential.android.core.RichText
import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.str
import kotlinx.coroutines.asContextElement
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import java.io.File
import java.io.IOException
import java.security.MessageDigest

/**
 * How one call uses the cache (spec 8). It travels with the coroutine into the client's dispatcher thread, so the
 * generated client needs no change: the interceptor reads it from [CacheCall.current].
 */
class CacheCall(val mode: Mode = Mode.Network, val pin: Boolean = false) {
    enum class Mode { Network, CacheOnly }

    @Volatile var fetchedAt: Long? = null
    @Volatile var fromCache: Boolean = false
    @Volatile var offline: Boolean = false

    companion object {
        val current = ThreadLocal<CacheCall?>()
    }
}

suspend fun <T> withCache(call: CacheCall, block: suspend () -> T): T =
    withContext(CacheCall.current.asContextElement(call)) { block() }

/**
 * The HTTP-level cache of spec 8: every GET answer stored with its ETag; the next request sends If-None-Match and a
 * 304 reuses the stored body. Offline, the stored body answers. Key: site + method + path + query + user. Bodies are
 * files; rows are in Room. Unpinned entries are evicted least recently used beyond the limit.
 */
class HttpCache(
    private val dir: File,
    private val dao: CacheDao,
    private val limitBytes: () -> Long,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    init {
        dir.mkdirs()
    }

    fun key(siteId: String, userId: String, request: Request): String =
        sha1("$siteId|${request.method}|${request.url}|$userId")

    fun file(key: String) = File(dir, key)

    /** The OkHttp interceptor for one site and the user signed in there. */
    fun interceptor(siteId: String, userId: () -> String, isImage: Boolean = false): Interceptor = Interceptor { chain ->
        val request = chain.request()
        val call = CacheCall.current.get()
        if (request.method != "GET" || request.url.encodedPath.contains("/oauth/")) return@Interceptor chain.proceed(request)
        val user = if (isImage) "anonymous" else userId()
        // Personal data of A4 is never stored (spec 16).
        val storable = !request.url.encodedPath.contains("/users")
        val key = key(siteId, user, request)
        val entry = dao.getBlocking(key)?.takeIf { file(it.key).exists() }

        if (call?.mode == CacheCall.Mode.CacheOnly) {
            if (entry == null) return@Interceptor notCached(request)
            dao.touchBlocking(key, clock())
            call.fetchedAt = entry.fetchedAt
            call.fromCache = true
            return@Interceptor stored(request, entry, 200)
        }

        val outgoing = if (entry?.etag != null) request.newBuilder().header("If-None-Match", entry.etag).build() else request
        val response = try {
            chain.proceed(outgoing)
        } catch (e: IOException) {
            if (entry != null) {
                call?.apply { fetchedAt = entry.fetchedAt; fromCache = true; offline = true }
                return@Interceptor stored(request, entry, 200)
            }
            throw e
        }
        if (response.code == 304 && entry != null) {
            response.close()
            dao.revalidatedBlocking(key, clock())
            if (call?.pin == true && !entry.pinned) dao.putBlocking(entry.copy(pinned = true))
            call?.fetchedAt = clock()
            return@Interceptor stored(request, entry, 200)
        }
        if (response.code == 200 && storable) {
            val body = response.body ?: return@Interceptor response
            val bytes = body.bytes()
            val type = body.contentType()
            val now = clock()
            file(key).writeBytes(bytes)
            val meta = if (!isImage) describe(bytes) else null
            dao.putBlocking(
                CacheEntry(
                    key = key, siteId = siteId, userId = user, url = request.url.toString(),
                    etag = response.header("ETag"), contentType = type?.toString(), file = key, bytes = bytes.size.toLong(),
                    fetchedAt = now, lastAccess = now, pinned = call?.pin == true || entry?.pinned == true, isImage = isImage,
                    title = meta?.title, searchText = meta?.text, contentId = meta?.contentId, locationId = meta?.locationId,
                ),
            )
            call?.fetchedAt = now
            evict()
            return@Interceptor response.newBuilder().body(bytes.toResponseBody(type)).build()
        }
        response
    }

    private data class Meta(val title: String?, val text: String?, val contentId: Int?, val locationId: Int?)

    /** Name and plain text of a content answer for offline search; null for lists and other answers. */
    private fun describe(bytes: ByteArray): Meta? = runCatching {
        val json = AppJson.parseToJsonElement(bytes.decodeToString()) as? JsonObject ?: return null
        val id = json["id"].int ?: return null
        val name = json["name"].str ?: return null
        val text = (json["fields"] as? JsonObject)?.values?.joinToString(" ") { v ->
            v.str?.let { if (earth.exponential.android.core.RichTextMarkup.looksLikeHtml(it)) RichText.plainText(RichText.parse(it)) else it }
                ?: v["text"].str ?: RichText.plainText(RichText.parse(v["html"].str))
        }?.take(20_000)
        Meta(name, text, id, json["location"]["id"].int ?: json["mainLocationId"].int)
    }.getOrNull()

    private fun stored(request: Request, entry: CacheEntry, code: Int): Response = Response.Builder()
        .request(request)
        .protocol(Protocol.HTTP_1_1)
        .code(code)
        .message("OK")
        .header("X-Exp-Cache", "stored")
        .apply { entry.etag?.let { header("ETag", it) } }
        .body(file(entry.key).readBytes().toResponseBody((entry.contentType ?: "application/json").toMediaTypeOrNull()))
        .build()

    private fun notCached(request: Request): Response = Response.Builder()
        .request(request)
        .protocol(Protocol.HTTP_1_1)
        .code(504)
        .message("Not cached")
        .body("""{"status":504,"code":"not_cached","title":"Not cached"}""".toResponseBody("application/problem+json".toMediaTypeOrNull()))
        .build()

    /** LRU eviction of unpinned entries beyond the limit (spec 8). */
    @Synchronized
    fun evict() {
        val limit = limitBytes()
        var total = dao.totalBytesBlocking()
        while (total > limit) {
            val batch = dao.oldestUnpinnedBlocking(50)
            if (batch.isEmpty()) return
            for (e in batch) {
                file(e.key).delete()
                dao.deleteBlocking(e.key)
                total -= e.bytes
                if (total <= limit) return
            }
        }
    }

    /** Sign-out: the site's private answers go (spec 8); the anonymous cache stays. */
    suspend fun clearPrivate(siteId: String) {
        val entries = dao.privateEntries(siteId)
        entries.forEach { file(it.key).delete() }
        dao.delete(entries.map { it.key })
    }

    /** S1 "Clear offline data": everything, pinned included. */
    suspend fun clearAll() {
        val entries = dao.all()
        entries.forEach { file(it.key).delete() }
        dao.delete(entries.map { it.key })
    }

    suspend fun unpin(keys: List<String>) = dao.setPinned(keys, false)

    companion object {
        fun sha1(s: String): String = MessageDigest.getInstance("SHA-1").digest(s.toByteArray()).joinToString("") { "%02x".format(it) }
    }
}
