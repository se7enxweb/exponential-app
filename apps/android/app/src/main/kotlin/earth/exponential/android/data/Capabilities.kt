// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.data

import earth.exponential.android.core.AppConfig
import earth.exponential.android.core.AppError
import earth.exponential.android.core.arr
import earth.exponential.android.core.bool
import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.items
import earth.exponential.android.core.str
import kotlinx.serialization.json.JsonElement

enum class AppMode { Reader, Editor, Admin }

/** What a site offers the signed-in user (spec 2, 15). Discovered on site switch and every 30 minutes. */
data class Capabilities(
    val userId: Int? = null,
    val userLogin: String? = null,
    val userName: String? = null,
    val anonymous: Boolean = true,
    val siteaccess: String? = null,
    val languages: List<String> = emptyList(),
    val translations: List<Pair<String, String>> = emptyList(),
    val rootNodeId: Int? = null,
    val graphQL: Boolean = false,
    val featureSets: Set<String> = emptySet(),
    val functions: Map<String, String> = emptyMap(),
    val discoveredAt: Long = 0,
) {
    val signedIn: Boolean get() = !anonymous && userId != null

    fun allows(function: String) = functions[function].let { it == "yes" || it == "limited" }

    val editorAvailable: Boolean
        get() {
            if (!signedIn) return false
            if ("access" in featureSets && functions.isNotEmpty()) return EDITOR_FUNCTIONS.any(::allows)
            return graphQL
        }

    val adminAvailable: Boolean
        get() {
            if (!signedIn) return false
            if ("access" in featureSets && functions.isNotEmpty() && ADMIN_FUNCTIONS.any(::allows)) return true
            return featureSets.any { it in ADMIN_SETS }
        }

    fun modes(config: AppConfig.Modes): List<AppMode> = buildList {
        if (config.reader) add(AppMode.Reader)
        if (config.editor && editorAvailable) add(AppMode.Editor)
        if (config.admin && adminAvailable) add(AppMode.Admin)
    }

    fun has(set: String) = set in featureSets

    fun applySession(data: JsonElement): Capabilities {
        val user = data["currentUser"]
        val sa = data["siteaccess"]
        return copy(
            userId = user["id"].int,
            userLogin = user["login"].str,
            userName = user["name"].str,
            anonymous = user["anonymous"].bool ?: true,
            siteaccess = sa["name"].str,
            languages = sa["languages"].arr.mapNotNull { it.str },
            rootNodeId = sa["rootNodeId"].int,
            translations = data["translations"].arr.mapNotNull { t -> t["code"].str?.let { it to (t["name"].str ?: it) } },
            graphQL = true,
        )
    }

    fun applyOperations(data: JsonElement): Capabilities =
        copy(featureSets = data["sets"].arr.mapNotNull { it["set"].str ?: it.str }.toSet())

    fun applyAccess(data: JsonElement): Capabilities = copy(
        functions = functions + data.items().mapNotNull { item ->
            val m = item["module"].str ?: return@mapNotNull null
            val f = item["function"].str ?: return@mapNotNull null
            "$m/$f" to (item["access"].str ?: "no")
        },
    )

    companion object {
        val EDITOR_FUNCTIONS = listOf("content/create", "content/edit")
        val ADMIN_FUNCTIONS = listOf("setup/managecache", "setup/system_info", "user/read")
        val ADMIN_SETS = setOf("editorial", "notifications", "users", "cache", "health", "analytics")

        /** spec 15: GraphQL Session, then /operations (404 = none, gap G15), then access.check when the set is on. */
        suspend fun discover(graphQL: GraphQLClient, operations: OperationsClient, now: Long): Capabilities {
            var caps = Capabilities(discoveredAt = now)
            var offline = false
            try {
                caps = caps.applySession(graphQL.run("Session"))
            } catch (e: AppError.Offline) {
                offline = true
            } catch (_: AppError) {
            }
            if (offline) throw AppError.Offline
            runCatching { operations.get("operations") }.getOrNull()?.let { caps = caps.applyOperations(it) }
            if (caps.has("access") && caps.signedIn) {
                runCatching {
                    operations.get("access/check", mapOf("functions" to (EDITOR_FUNCTIONS + ADMIN_FUNCTIONS).joinToString(",")))
                }.getOrNull()?.let { caps = caps.applyAccess(it) }
            }
            return caps
        }
    }
}
