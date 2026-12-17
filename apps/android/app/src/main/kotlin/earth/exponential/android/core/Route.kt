// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.core

import java.net.URI
import java.net.URLDecoder

/** The routes of spec 3.3, the same on every platform. Android receives them as `{deepLinkScheme}://...` links. */
sealed class Route {
    object Home : Route()
    data class Site(val siteId: String) : Route()
    data class Browse(val locationId: Int?) : Route()
    data class ContentById(val contentId: Int) : Route()
    data class LocationById(val locationId: Int) : Route()
    data class Path(val alias: String) : Route()
    data class Search(val query: String, val classes: List<String>) : Route()
    object Saved : Route()
    object Drafts : Route()
    data class NewContent(val parentLocationId: Int?, val classIdentifier: String?) : Route()
    object Media : Route()
    data class Edit(val contentId: Int, val version: Int?, val language: String?) : Route()
    data class ObjectTab(val contentId: Int, val tab: Tab) : Route()
    data class Admin(val screen: AdminScreen) : Route()
    object Settings : Route()
    object SignIn : Route()
    object About : Route()
    data class AddSite(val url: String?) : Route()
    data class OAuthCallback(val code: String?, val state: String?, val error: String?) : Route()

    enum class Tab { Versions, Locations, Translations }

    enum class AdminScreen(val path: String) {
        Dashboard(""), Approvals("approvals"), Notifications("notifications"), Users("users"), Cache("cache"), System("system")
    }

    /** The route as a path, the form web uses and deep links carry after the scheme. */
    fun path(): String = when (this) {
        Home -> "/"
        is Site -> "/s/$siteId"
        is Browse -> if (locationId == null) "/browse" else "/browse/$locationId"
        is ContentById -> "/content/$contentId"
        is LocationById -> "/location/$locationId"
        is Path -> "/path/" + alias.trimStart('/')
        is Search -> "/search?q=" + enc(query) + if (classes.isEmpty()) "" else "&classes=" + enc(classes.joinToString(","))
        Saved -> "/saved"
        Drafts -> "/edit/drafts"
        is NewContent -> "/edit/new" + listOfNotNull(parentLocationId?.let { "parent=$it" }, classIdentifier?.let { "class=" + enc(it) })
            .joinToString("&").let { if (it.isEmpty()) "" else "?$it" }
        Media -> "/edit/media"
        is Edit -> "/edit/$contentId/" + (version?.toString() ?: "current") + (language?.let { "?language=" + enc(it) } ?: "")
        is ObjectTab -> "/edit/$contentId/" + tab.name.lowercase()
        is Admin -> if (screen == AdminScreen.Dashboard) "/admin" else "/admin/" + screen.path
        Settings -> "/settings"
        SignIn -> "/signin"
        About -> "/about"
        is AddSite -> "/add-site" + (url?.let { "?url=" + enc(it) } ?: "")
        is OAuthCallback -> "/oauth/callback"
    }

    companion object {
        private fun enc(s: String) = java.net.URLEncoder.encode(s, "UTF-8").replace("+", "%20")
        private fun dec(s: String) = URLDecoder.decode(s.replace("+", "%2B"), "UTF-8")

        /**
         * Parses a deep link (`scheme://edit/12/current`, `scheme:/oauth/callback?...`) or a bare path (`/browse/2`).
         * Unknown routes are null.
         */
        fun parse(link: String): Route? {
            var raw = link.trim()
            // https app links (spec G9): the path after the host, below an optional /android prefix
            Regex("^https?://[^/]+(/.*)?$", RegexOption.IGNORE_CASE).find(raw)?.let { m ->
                raw = (m.groupValues[1].ifEmpty { "/" }).let { if (it.startsWith("/android/")) it.removePrefix("/android") else it }
            }
            val afterScheme = Regex("^[a-zA-Z][a-zA-Z0-9+.-]*:(.*)$").find(raw)?.groupValues?.get(1) ?: raw
            // scheme://host/path -> host is the first segment; scheme:/path -> path
            var rest = when {
                afterScheme.startsWith("//") -> "/" + afterScheme.removePrefix("//")
                afterScheme.startsWith("/") -> afterScheme
                else -> "/$afterScheme"
            }
            val fragment = rest.indexOf('#')
            if (fragment >= 0) rest = rest.substring(0, fragment)
            val q = rest.indexOf('?')
            val pathPart = if (q >= 0) rest.substring(0, q) else rest
            val query = if (q >= 0) parseQuery(rest.substring(q + 1)) else emptyMap()
            val segs = pathPart.split('/').filter { it.isNotEmpty() }.map(::dec)
            return when {
                segs.isEmpty() -> Home
                segs[0] == "s" && segs.size == 2 -> Site(segs[1])
                segs[0] == "browse" && segs.size == 1 -> Browse(null)
                segs[0] == "browse" && segs.size == 2 -> segs[1].toIntOrNull()?.let { Browse(it) }
                segs[0] == "content" && segs.size == 2 -> segs[1].toIntOrNull()?.let { ContentById(it) }
                segs[0] == "location" && segs.size == 2 -> segs[1].toIntOrNull()?.let { LocationById(it) }
                segs[0] == "path" -> Path("/" + segs.drop(1).joinToString("/"))
                segs[0] == "search" && segs.size == 1 -> Search(query["q"].orEmpty(),
                    query["classes"]?.split(',')?.map { it.trim() }?.filter { it.isNotEmpty() }.orEmpty())
                segs[0] == "saved" && segs.size == 1 -> Saved
                segs[0] == "edit" -> parseEdit(segs.drop(1), query)
                segs[0] == "admin" && segs.size == 1 -> Admin(AdminScreen.Dashboard)
                segs[0] == "admin" && segs.size == 2 -> AdminScreen.entries.firstOrNull { it.path == segs[1] && it.path.isNotEmpty() }?.let { Admin(it) }
                segs[0] == "settings" && segs.size == 1 -> Settings
                segs[0] == "signin" && segs.size == 1 -> SignIn
                segs[0] == "about" && segs.size == 1 -> About
                segs[0] == "add-site" && segs.size == 1 -> AddSite(query["url"])
                segs[0] == "oauth" && segs.getOrNull(1) == "callback" -> OAuthCallback(query["code"], query["state"], query["error"])
                else -> null
            }
        }

        private fun parseEdit(segs: List<String>, query: Map<String, String>): Route? = when {
            segs.size == 1 && segs[0] == "drafts" -> Drafts
            segs.size == 1 && segs[0] == "media" -> Media
            segs.size == 1 && segs[0] == "new" -> NewContent(query["parent"]?.toIntOrNull(), query["class"])
            segs.size == 2 && segs[0].toIntOrNull() != null -> {
                val id = segs[0].toInt()
                when (segs[1]) {
                    "current" -> Edit(id, null, query["language"])
                    "versions" -> ObjectTab(id, Tab.Versions)
                    "locations" -> ObjectTab(id, Tab.Locations)
                    "translations" -> ObjectTab(id, Tab.Translations)
                    else -> segs[1].toIntOrNull()?.let { Edit(id, it, query["language"]) }
                }
            }
            else -> null
        }

        fun parseQuery(q: String): Map<String, String> = q.split('&').filter { it.isNotEmpty() }.associate {
            val i = it.indexOf('=')
            if (i < 0) dec(it) to "" else dec(it.substring(0, i)) to dec(it.substring(i + 1))
        }

        /** Whether [uri] is a site's public address (a share link) of a known site, and its alias path. */
        fun sitePath(uri: String, siteBaseUrls: List<String>): String? {
            val u = runCatching { URI(uri) }.getOrNull() ?: return null
            for (base in siteBaseUrls) {
                val b = runCatching { URI(base.trimEnd('/')) }.getOrNull() ?: continue
                if (u.host.equals(b.host, true) && (u.path ?: "").startsWith(b.path ?: "")) {
                    return "/" + (u.path ?: "").removePrefix(b.path ?: "").trimStart('/')
                }
            }
            return null
        }
    }
}
