// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.data

import earth.exponential.android.core.arr
import earth.exponential.android.core.get
import earth.exponential.android.core.str
import earth.exponential.client.models.Content
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import okhttp3.OkHttpClient
import okhttp3.Request

/** "Save offline" (spec 8): the content, its images (alias large), relations' summaries, a container's first 50 children. */
class Offline(private val dao: CacheDao, private val imageHttp: OkHttpClient, private val imageAlias: String) {
    fun pinnedIds(siteId: String): Flow<Set<Int>> = dao.pinnedContent(siteId).map { list -> list.mapNotNull { it.contentId }.toSet() }

    fun pinnedItems(siteId: String) = dao.pinnedContent(siteId)

    suspend fun pin(api: SiteApi, item: Content) {
        val locationId = item.location?.id ?: item.mainLocationId
        val relations = relationIds(item.fields)
        api.pinned {
            if (locationId != null) {
                location(locationId)
                runCatching { children(locationId, limit = 50) }
            } else content(item.id)
            for (ref in relations) runCatching { content(ref) }
        }
        val urls = imageUrls(item.fields)
        withContext(Dispatchers.IO) {
            withCache(CacheCall(CacheCall.Mode.Network, pin = true)) {
                for (u in urls) runCatching { imageHttp.newCall(Request.Builder().url(u).build()).execute().close() }
            }
        }
    }

    suspend fun unpin(siteId: String, content: Content) {
        val urls = imageUrls(content.fields).toSet()
        val keys = (dao.pinnedEntries(siteId) + dao.pinnedEntries("images"))
            .filter { it.contentId == content.id || it.url in urls || it.locationId == (content.location?.id ?: -1) }
            .map { it.key }
        dao.setPinned(keys, false)
    }

    /** "Refresh all": every pinned answer of the site again, through the ETag cache. */
    suspend fun refreshAll(api: SiteApi) {
        val entries = dao.pinnedEntries(api.site.id)
        withContext(Dispatchers.IO) {
            withCache(CacheCall(CacheCall.Mode.Network, pin = true)) {
                for (e in entries) runCatching { api.http.newCall(Request.Builder().url(e.url).build()).execute().close() }
            }
        }
    }

    suspend fun bytes(siteId: String, contentId: Int): Long = dao.pinnedBytes(siteId, contentId, emptyList())

    private fun imageUrls(fields: Map<String, JsonElement>): List<String> = fields.values.mapNotNull { v ->
        if (v is JsonObject && v.containsKey("variations")) {
            v["variations"].arr.firstOrNull { it["alias"].str == imageAlias }?.get("url").str ?: v["url"].str
        } else null
    }

    private fun relationIds(fields: Map<String, JsonElement>): List<Int> = fields.values.flatMap { v ->
        val list = if (v is kotlinx.serialization.json.JsonArray) v.toList() else listOf(v)
        list.mapNotNull { item -> if (item is JsonObject && item.containsKey("classIdentifier") && item.containsKey("id")) item["id"]?.let { (it as? kotlinx.serialization.json.JsonPrimitive)?.content?.toIntOrNull() } else null }
    }.distinct().take(20)
}
