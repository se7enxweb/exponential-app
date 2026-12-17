// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui

import androidx.navigation.NavHostController
import earth.exponential.android.core.Route
import earth.exponential.android.data.AppMode
import java.net.URLEncoder

/** Navigation by the routes of spec 3.3 on top of navigation-compose. */
class Nav(val controller: NavHostController, private val onSignIn: () -> Unit, private val onSite: (String) -> Unit, private val onMode: (AppMode) -> Unit) {
    fun go(route: Route) {
        when (route) {
            Route.SignIn -> { onSignIn(); return }
            is Route.Site -> { onSite(route.siteId); controller.navigate("home") { popUpTo(0) }; return }
            is Route.OAuthCallback -> return
            else -> {}
        }
        modeOf(route)?.let(onMode)
        controller.navigate(path(route)) { launchSingleTop = true }
    }

    /** A destination of the navigation bar: the stack below it is replaced. */
    fun tab(route: Route) {
        controller.navigate(path(route)) {
            popUpTo(controller.graph.startDestinationId) { saveState = true }
            launchSingleTop = true
            restoreState = true
        }
    }

    fun editLocal(localId: String) = controller.navigate("edit?cid=-1&version=-1&lang=&local=${enc(localId)}")

    fun back() {
        controller.popBackStack()
    }

    companion object {
        fun enc(s: String): String = URLEncoder.encode(s, "UTF-8")

        fun modeOf(route: Route): AppMode? = when (route) {
            Route.Drafts, Route.Media, is Route.NewContent, is Route.Edit, is Route.ObjectTab -> AppMode.Editor
            is Route.Admin -> AppMode.Admin
            Route.Home, is Route.Browse, Route.Saved, is Route.Search -> AppMode.Reader
            else -> null
        }

        fun path(route: Route): String = when (route) {
            Route.Home -> "home"
            is Route.Browse -> "browse?loc=${route.locationId ?: -1}"
            is Route.LocationById -> "location/${route.locationId}"
            is Route.ContentById -> "content/${route.contentId}"
            is Route.Path -> "path?alias=${enc(route.alias)}"
            is Route.Search -> "search?q=${enc(route.query)}&classes=${enc(route.classes.joinToString(","))}"
            Route.Saved -> "saved"
            Route.Drafts -> "drafts"
            is Route.NewContent -> "create?parent=${route.parentLocationId ?: -1}&cls=${enc(route.classIdentifier ?: "")}"
            Route.Media -> "media"
            is Route.Edit -> "edit?cid=${route.contentId}&version=${route.version ?: -1}&lang=${enc(route.language ?: "")}&local="
            is Route.ObjectTab -> "object/${route.contentId}?tab=${route.tab.name}"
            is Route.Admin -> "admin/${route.screen.name}"
            Route.Settings -> "settings?add="
            is Route.AddSite -> "settings?add=${enc(route.url ?: "https://")}"
            Route.About -> "about"
            Route.SignIn, is Route.Site, is Route.OAuthCallback -> "home"
        }
    }
}
