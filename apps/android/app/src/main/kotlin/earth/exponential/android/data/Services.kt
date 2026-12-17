// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.data

import earth.exponential.android.core.arr
import earth.exponential.android.core.bool
import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.items
import earth.exponential.android.core.str
import kotlinx.serialization.json.JsonElement
import java.time.LocalDate

/** The Admin mode operations (spec A1–A6, 5.2), as kept JSON: the screens read the documented keys. */
class AdminService(private val ops: OperationsClient) {
    suspend fun healthStatus() = ops.get("health/status")
    suspend fun healthReady() = ops.get("health/ready")
    suspend fun version() = ops.get("version")
    suspend fun operations() = ops.get("operations")

    suspend fun inbox(approverOnly: Boolean = true) = ops.get("editorial/inbox", if (approverOnly) mapOf("role" to "approver") else emptyMap())
    suspend fun approve(item: Int, comment: String?) = ops.post("editorial/approvals/$item/approve", comment?.let { mapOf("comment" to it) } ?: emptyMap())
    suspend fun reject(item: Int, comment: String?) = ops.post("editorial/approvals/$item/reject", comment?.let { mapOf("comment" to it) } ?: emptyMap())
    suspend fun comment(item: Int, text: String) = ops.post("editorial/approvals/$item/comments", mapOf("text" to text))

    suspend fun notifications(unreadOnly: Boolean, offset: Int = 0) =
        ops.get("notifications/notifications", mapOf("limit" to "50", "offset" to offset.toString(), "state" to if (unreadOnly) "unread" else null))
    suspend fun unreadCount(): Int? = ops.get("notifications/unread-count").let { it["unread"].int ?: it["count"].int ?: it.int }
    suspend fun markRead(id: Int, read: Boolean = true) = ops.post("notifications/notifications/$id/read", mapOf("read" to read))
    suspend fun markAllRead() = ops.post("notifications/read-all")
    suspend fun dismiss(id: Int) = ops.post("notifications/notifications/$id", method = "DELETE")
    suspend fun notificationTypes() = ops.get("notifications/types")
    suspend fun preferences() = ops.get("notifications/preferences")
    suspend fun setPreference(type: String, channel: String, enabled: Boolean) =
        ops.post("notifications/preferences", mapOf("type" to type, "channel" to channel, "enabled" to enabled), method = "PUT")

    suspend fun users(query: String, offset: Int = 0) =
        ops.get("users", mapOf("limit" to "50", "offset" to offset.toString(), "q" to query.ifBlank { null }))
    suspend fun user(id: Int) = ops.get("users/$id")
    suspend fun groups() = ops.get("users/groups")

    suspend fun cacheStatus() = ops.get("cache/status")
    suspend fun purge(tags: List<String>, all: Boolean, subtree: Int? = null) =
        ops.post("cache/purge", buildMap<String, Any?> {
            put("tags", tags + listOfNotNull(subtree?.let { "p$it" }))
            put("all", all)
        })

    suspend fun publishing(days: Int, today: LocalDate = LocalDate.now()) =
        ops.get("analytics/publishing", mapOf("from" to today.minusDays((days - 1).toLong()).toString(), "to" to today.toString()))
    suspend fun popular(limit: Int = 5) = ops.get("analytics/popular", mapOf("limit" to limit.toString()))

    companion object {
        fun publishedTotal(answer: JsonElement): Int =
            answer["total"].int ?: (answer["days"].arr.ifEmpty { answer.items() }).sumOf { it["count"].int ?: it["total"].int ?: 0 }

        fun healthOk(status: JsonElement?): Boolean? {
            status["status"].str?.let { return it.equals("ok", true) || it.equals("pass", true) }
            val checks = status["checks"].arr
            if (checks.isEmpty()) return null
            return checks.all { it["ok"].bool ?: (it["status"].str?.equals("ok", true) ?: false) }
        }

        /** The diagnostic summary of A6: versions, hashes, sets, checks; no secrets and no personal data. */
        fun diagnosticSummary(site: Site, version: JsonElement?, health: JsonElement?, sets: Set<String>, appVersion: String): String = buildList {
            add("App: Android $appVersion")
            add("Site: ${site.host}")
            if (version != null) {
                add("Kernel: ${version["kernel"].str}")
                add("Siteaccess: ${version["siteaccess"].str}")
                add("API: ${version["api"].int} (schema ${version["schemaHash"].str})")
            }
            add("Feature sets: " + if (sets.isEmpty()) "none" else sets.sorted().joinToString(", "))
            for (check in health["checks"].arr) {
                val name = check["name"].str ?: continue
                add("Check $name: " + if (check["ok"].bool ?: (check["status"].str == "ok")) "ok" else "failed")
            }
        }.joinToString("\n")
    }
}

/** E1, E3, E7: the editorial set (kernel doc headless/versions-and-editorial.md). */
class EditorialService(private val ops: OperationsClient) {
    suspend fun versions(objectId: Int, status: String? = null) =
        ops.get("editorial/objects/$objectId/versions", mapOf("limit" to "50", "status" to status)).items()
    suspend fun diff(objectId: Int, from: Int, to: Int?, language: String? = null) =
        ops.get("editorial/objects/$objectId/diff", mapOf("from" to from.toString(), "to" to to?.toString(), "language" to language))
    suspend fun createDraft(objectId: Int, fromVersion: Int?, language: String?) =
        ops.post("editorial/objects/$objectId/drafts", buildMap<String, Any?> { fromVersion?.let { put("fromVersion", it) }; language?.let { put("language", it) } })
    suspend fun discard(objectId: Int, version: Int) = ops.post("editorial/objects/$objectId/versions/$version/discard")
    suspend fun form(objectId: Int, version: Int) = ops.get("editorial/objects/$objectId/versions/$version/form")
    suspend fun editing(objectId: Int) = ops.get("editorial/objects/$objectId/editing")
    suspend fun lockAcquire(objectId: Int, language: String?) = ops.post("editorial/objects/$objectId/lock", buildMap<String, Any?> { language?.let { put("language", it) } })
    suspend fun lockRelease(objectId: Int) = ops.post("editorial/objects/$objectId/lock/release")
    suspend fun schedule(objectId: Int) = ops.get("editorial/objects/$objectId/schedule")
    suspend fun setSchedule(objectId: Int, version: Int, publishAt: String?, takeDownAt: String?, publish: Boolean) =
        ops.post("editorial/objects/$objectId/versions/$version/schedule", mapOf("publishAt" to publishAt, "takeDownAt" to takeDownAt, "publish" to publish))
}

/** R5 server bookmarks (set `bookmarks`). */
class BookmarkService(private val ops: OperationsClient) {
    suspend fun list() = ops.get("bookmarks/bookmarks", mapOf("limit" to "200")).items()
    suspend fun add(locationId: Int) = ops.post("bookmarks/bookmarks", mapOf("nodeId" to locationId))
    suspend fun remove(id: String) = ops.post("bookmarks/bookmarks/$id", method = "DELETE")
}

/** R4 suggestions (set `search`). */
class SearchExtras(private val ops: OperationsClient) {
    suspend fun suggest(q: String): List<String> =
        ops.get("search/suggest", mapOf("q" to q)).let { a -> (a["suggestions"].arr.ifEmpty { a.items() }).mapNotNull { it.str ?: it["text"].str ?: it["name"].str } }
}

/** S1 account (set `account`). */
class AccountService(private val ops: OperationsClient) {
    suspend fun me() = ops.get("account/me")
    suspend fun sessions() = ops.get("account/sessions").items()
    suspend fun revoke(id: String) = ops.post("account/sessions/$id", method = "DELETE")

    /** Sign-out with the set on: ends the current server session too (spec 6). */
    suspend fun revokeCurrent() {
        sessions().firstOrNull { it["current"].bool == true }?.let { s -> (s["id"].str ?: s["id"].int?.toString())?.let { revoke(it) } }
    }
}
