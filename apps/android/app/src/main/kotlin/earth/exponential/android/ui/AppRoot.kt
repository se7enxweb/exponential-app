// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import earth.exponential.android.AppContainer
import earth.exponential.android.MainActivity
import earth.exponential.android.R
import earth.exponential.android.container
import earth.exponential.android.core.Route
import earth.exponential.android.data.AppMode
import earth.exponential.android.data.Site
import earth.exponential.android.ui.admin.AdminScreen
import earth.exponential.android.ui.editor.CreateScreen
import earth.exponential.android.ui.editor.DraftsScreen
import earth.exponential.android.ui.editor.EditScreen
import earth.exponential.android.ui.editor.MediaScreen
import earth.exponential.android.ui.editor.ObjectScreen
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.reader.BrowseScreen
import earth.exponential.android.ui.reader.ContentScreen
import earth.exponential.android.ui.reader.HomeScreen
import earth.exponential.android.ui.reader.SavedScreen
import earth.exponential.android.ui.reader.SearchScreen
import earth.exponential.android.ui.settings.AboutScreen
import earth.exponential.android.ui.settings.LicenseScreen
import earth.exponential.android.ui.settings.NoSitesScreen
import earth.exponential.android.ui.settings.SettingsScreen
import earth.exponential.android.ui.settings.SignInSheet
import earth.exponential.android.ui.theme.ExpTheme
import kotlinx.coroutines.flow.Flow

/** The app with its theme and the in-app text size (spec S1: 85 % to 200 % on top of the system size). */
@Composable
fun AppRoot(activity: MainActivity, incoming: Flow<Route>) {
    val container = activity.container
    val settings by container.settings.settings.collectAsStateWithLifecycle()
    ExpTheme(settings, container.config.brand.primary, container.config.brand.secondary) {
        val density = LocalDensity.current
        CompositionLocalProvider(LocalDensity provides Density(density.density, density.fontScale * settings.textScale)) {
            val model: AppModel = viewModel { AppModel(container) }
            Shell(model, incoming)
        }
    }
}

/** A destination of the navigation bar or rail. */
data class Destination(val route: Route, val path: String, val label: Int, val icon: ImageVector, val tag: String)

fun destinations(mode: AppMode, caps: earth.exponential.android.data.Capabilities?): List<Destination> = when (mode) {
    AppMode.Reader -> listOf(
        Destination(Route.Home, "home", R.string.navHome, ExpIcons.home, "nav_home"),
        Destination(Route.Browse(null), "browse", R.string.navBrowse, ExpIcons.browse, "nav_browse"),
        Destination(Route.Search("", emptyList()), "search", R.string.navSearch, ExpIcons.search, "nav_search"),
        Destination(Route.Saved, "saved", R.string.navSaved, ExpIcons.saved, "nav_saved"),
        Destination(Route.Settings, "settings", R.string.navSettings, ExpIcons.settings, "nav_settings"),
    )
    AppMode.Editor -> listOf(
        Destination(Route.Drafts, "drafts", R.string.navDrafts, ExpIcons.drafts, "nav_drafts"),
        Destination(Route.NewContent(null, null), "create", R.string.navCreate, ExpIcons.create, "nav_create"),
        Destination(Route.Media, "media", R.string.navMedia, ExpIcons.media, "nav_media"),
        Destination(Route.Settings, "settings", R.string.navSettings, ExpIcons.settings, "nav_settings"),
    )
    AppMode.Admin -> buildList {
        add(Destination(Route.Admin(Route.AdminScreen.Dashboard), "admin/Dashboard", R.string.navDashboard, ExpIcons.dashboard, "nav_dashboard"))
        if (caps?.has("editorial") == true) add(Destination(Route.Admin(Route.AdminScreen.Approvals), "admin/Approvals", R.string.navApprovals, ExpIcons.approvals, "nav_approvals"))
        if (caps?.has("notifications") == true) add(Destination(Route.Admin(Route.AdminScreen.Notifications), "admin/Notifications", R.string.navNotifications, ExpIcons.notifications, "nav_notifications"))
        if (caps?.has("users") == true) add(Destination(Route.Admin(Route.AdminScreen.Users), "admin/Users", R.string.navUsers, ExpIcons.users, "nav_users"))
        if (caps?.has("cache") == true) add(Destination(Route.Admin(Route.AdminScreen.Cache), "admin/Cache", R.string.navCache, ExpIcons.cache, "nav_cache"))
        add(Destination(Route.Admin(Route.AdminScreen.System), "admin/System", R.string.navSystem, ExpIcons.system, "nav_system"))
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Shell(model: AppModel, incoming: Flow<Route>) {
    val container = model.container
    val controller = rememberNavController()
    val site by model.site.collectAsStateWithLifecycle()
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val modes by model.modes.collectAsStateWithLifecycle()
    val mode by model.mode.collectAsStateWithLifecycle()
    val unread by model.unreadCount.collectAsStateWithLifecycle()
    var showSignIn by rememberSaveable { mutableStateOf(false) }
    val snackbar = remember { SnackbarHostState() }
    val context = LocalContext.current
    val nav = remember(controller) {
        Nav(controller, onSignIn = { showSignIn = true }, onSite = { model.selectSite(it) }, onMode = { model.setMode(it) })
    }

    LaunchedEffect(incoming) {
        incoming.collect { route ->
            if (route is Route.OAuthCallback) model.completeSignIn(route) else nav.go(route)
        }
    }
    val messages = rememberMessages(model)
    LaunchedEffect(Unit) {
        model.messages.collect { snackbar.showSnackbar(messages(it)) }
    }

    val current = site
    if (current == null) {
        NoSitesScreen(model)
        return
    }

    val width = LocalConfiguration.current.screenWidthDp
    val compact = width < 600
    val wide = width >= 1024
    val items = destinations(mode, caps)
    val bottomItems = if (compact) items.take(5) else items
    val backStack by controller.currentBackStackEntryAsState()
    val currentPath = backStack?.destination?.route.orEmpty()
    val currentScreen = backStack?.arguments?.getString("screen")
    fun selected(d: Destination) = if (d.path.startsWith("admin/")) currentPath.startsWith("admin/") && d.path == "admin/$currentScreen"
        else currentPath.startsWith(d.path)

    Scaffold(
        topBar = {
            Column {
                TopAppBar(
                    navigationIcon = { SiteSwitcher(model, current, onAdd = { nav.go(Route.AddSite(null)) }, onManage = { nav.go(Route.Settings) }) },
                    title = {
                        Text(current.name, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.testTag("site_title"))
                    },
                    actions = {
                        if (!compact && modes.size > 1) ModeSwitcher(modes, mode) { m -> model.setMode(m); nav.tab(destinations(m, caps).first().route) }
                        OverflowMenu(model, current, caps?.signedIn == true, nav, onSignIn = { showSignIn = true })
                    },
                )
                if (compact && modes.size > 1) {
                    Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp), contentAlignment = Alignment.Center) {
                        ModeSwitcher(modes, mode) { m -> model.setMode(m); nav.tab(destinations(m, caps).first().route) }
                    }
                }
            }
        },
        bottomBar = {
            if (compact) NavigationBar {
                bottomItems.forEach { d ->
                    NavigationBarItem(
                        selected = selected(d),
                        onClick = { nav.tab(d.route) },
                        icon = { NavIcon(d, unread) },
                        label = { Text(stringResource(d.label), maxLines = 1, overflow = TextOverflow.Ellipsis) },
                        modifier = Modifier.testTag(d.tag),
                    )
                }
            }
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        Row(Modifier.fillMaxSize().padding(padding)) {
            if (!compact) NavigationRail {
                items.forEach { d ->
                    NavigationRailItem(
                        selected = selected(d),
                        onClick = { nav.tab(d.route) },
                        icon = { NavIcon(d, unread) },
                        label = { Text(stringResource(d.label)) },
                        modifier = Modifier.testTag(d.tag),
                    )
                }
            }
            Box(Modifier.weight(1f).fillMaxSize()) {
                Graph(model, current, nav, wide)
            }
        }
    }

    if (showSignIn) SignInSheet(model, current, onDismiss = { showSignIn = false })
}

@Composable
private fun rememberMessages(model: AppModel): (UiMessage) -> String {
    val context = LocalContext.current
    return remember(context) {
        { m ->
            when (m) {
                is UiMessage.Text -> if (m.arg != null) context.getString(m.resId, m.arg) else context.getString(m.resId)
                is UiMessage.Error -> errorTextPlain(context, m.error)
            }
        }
    }
}

@Composable
private fun NavIcon(d: Destination, unread: Int?) {
    if (d.route == Route.Admin(Route.AdminScreen.Notifications) && (unread ?: 0) > 0) {
        BadgedBox(badge = { Badge { Text(unread.toString()) } }) { ExpIcon(d.icon, null) }
    } else ExpIcon(d.icon, null)
}

@Composable
private fun ModeSwitcher(modes: List<AppMode>, mode: AppMode, onMode: (AppMode) -> Unit) {
    SingleChoiceSegmentedButtonRow(Modifier.testTag("mode_switcher")) {
        modes.forEachIndexed { i, m ->
            SegmentedButton(
                selected = m == mode,
                onClick = { onMode(m) },
                shape = SegmentedButtonDefaults.itemShape(i, modes.size),
                modifier = Modifier.testTag("mode_${m.name.lowercase()}"),
            ) {
                Text(stringResource(when (m) { AppMode.Reader -> R.string.modeReader; AppMode.Editor -> R.string.modeEditor; AppMode.Admin -> R.string.modeAdmin }))
            }
        }
    }
}

/** spec 3.1: the current site's avatar; tap or long press lists the sites. */
@Composable
private fun SiteSwitcher(model: AppModel, site: Site, onAdd: () -> Unit, onManage: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    val sites by model.container.sites.sites.collectAsStateWithLifecycle()
    val label = stringResource(R.string.siteSwitch)
    Box {
        Surface(
            shape = CircleShape, color = MaterialTheme.colorScheme.primaryContainer,
            modifier = Modifier.padding(8.dp).size(40.dp)
                .semantics { contentDescription = "$label: ${site.name}" }
                .combinedClickable(onClick = { open = true }, onLongClick = { open = true }),
        ) {
            Box(contentAlignment = Alignment.Center) {
                Text(site.name.take(1).uppercase(), style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.onPrimaryContainer)
            }
        }
        DropdownMenu(open, onDismissRequest = { open = false }) {
            sites.forEach { s ->
                DropdownMenuItem(
                    text = { Text(s.name) },
                    leadingIcon = { ExpIcon(if (s.id == site.id) ExpIcons.check else ExpIcons.site, null) },
                    onClick = { open = false; model.selectSite(s.id) },
                )
            }
            HorizontalDivider()
            if (model.container.sites.allowUserSites) {
                DropdownMenuItem(text = { Text(stringResource(R.string.actionAddSite)) }, leadingIcon = { ExpIcon(ExpIcons.create, null) }, onClick = { open = false; onAdd() })
            }
            DropdownMenuItem(text = { Text(stringResource(R.string.sitesTitle)) }, leadingIcon = { ExpIcon(ExpIcons.settings, null) }, onClick = { open = false; onManage() })
        }
    }
}

/** The overflow menu of the main app bar: doc.exponential.earth is its first item (spec S2, place 3). */
@Composable
private fun OverflowMenu(model: AppModel, site: Site, signedIn: Boolean, nav: Nav, onSignIn: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val config = model.config
    Box {
        IconButton(onClick = { open = true }, modifier = Modifier.testTag("overflow_menu")) { ExpIcon(ExpIcons.more, stringResource(R.string.a11yMoreOptions)) }
        DropdownMenu(open, onDismissRequest = { open = false }) {
            DropdownMenuItem(
                text = { Text(stringResource(R.string.menuDocumentation, config.app.name)) },
                leadingIcon = { ExpIcon(ExpIcons.help, null) },
                onClick = { open = false; openUrl(context, config.support.docsUrl) },
                modifier = Modifier.testTag("menu_documentation"),
            )
            DropdownMenuItem(text = { Text(stringResource(R.string.actionRefresh)) }, leadingIcon = { ExpIcon(ExpIcons.refresh, null) },
                onClick = { open = false; model.refreshNow() })
            if (signedIn) {
                DropdownMenuItem(text = { Text(stringResource(R.string.actionSignOut)) }, leadingIcon = { ExpIcon(ExpIcons.signout, null, mirror = true) },
                    onClick = { open = false; model.signOut(site) })
            } else {
                DropdownMenuItem(text = { Text(stringResource(R.string.actionSignIn)) }, leadingIcon = { ExpIcon(ExpIcons.signin, null, mirror = true) },
                    onClick = { open = false; onSignIn() }, modifier = Modifier.testTag("menu_signin"))
            }
            HorizontalDivider()
            DropdownMenuItem(text = { Text(stringResource(R.string.navSettings)) }, leadingIcon = { ExpIcon(ExpIcons.settings, null) },
                onClick = { open = false; nav.go(Route.Settings) })
            DropdownMenuItem(text = { Text(stringResource(R.string.aboutTitle)) }, leadingIcon = { ExpIcon(ExpIcons.about, null) },
                onClick = { open = false; nav.go(Route.About) }, modifier = Modifier.testTag("menu_about"))
        }
    }
}

@Composable
private fun Graph(model: AppModel, site: Site, nav: Nav, wide: Boolean) {
    val intArg = { name: String -> navArgument(name) { type = NavType.IntType; defaultValue = -1 } }
    val strArg = { name: String -> navArgument(name) { type = NavType.StringType; defaultValue = "" } }
    fun Int.orNull() = takeIf { it >= 0 }
    NavHost(nav.controller, startDestination = "home") {
        composable("home") { HomeScreen(model, site, nav) }
        composable("browse?loc={loc}", arguments = listOf(intArg("loc"))) { e -> BrowseScreen(model, site, nav, e.arguments?.getInt("loc")?.orNull(), wide) }
        composable("location/{loc}", arguments = listOf(intArg("loc"))) { e -> ContentScreen(model, site, nav, locationId = e.arguments?.getInt("loc")?.orNull()) }
        composable("content/{cid}", arguments = listOf(intArg("cid"))) { e -> ContentScreen(model, site, nav, contentId = e.arguments?.getInt("cid")?.orNull()) }
        composable("path?alias={alias}", arguments = listOf(strArg("alias"))) { e -> ContentScreen(model, site, nav, alias = e.arguments?.getString("alias")) }
        composable("search?q={q}&classes={classes}", arguments = listOf(strArg("q"), strArg("classes"))) { e ->
            SearchScreen(model, site, nav, e.arguments?.getString("q").orEmpty(), e.arguments?.getString("classes").orEmpty().split(',').filter { it.isNotBlank() })
        }
        composable("saved") { SavedScreen(model, site, nav) }
        composable("drafts") { DraftsScreen(model, site, nav) }
        composable("create?parent={parent}&cls={cls}", arguments = listOf(intArg("parent"), strArg("cls"))) { e ->
            CreateScreen(model, site, nav, e.arguments?.getInt("parent")?.orNull(), e.arguments?.getString("cls")?.ifBlank { null })
        }
        composable("edit?cid={cid}&version={version}&lang={lang}&local={local}", arguments = listOf(intArg("cid"), intArg("version"), strArg("lang"), strArg("local"))) { e ->
            EditScreen(
                model, site, nav,
                contentId = e.arguments?.getInt("cid")?.orNull(),
                version = e.arguments?.getInt("version")?.orNull(),
                language = e.arguments?.getString("lang")?.ifBlank { null },
                localId = e.arguments?.getString("local")?.ifBlank { null },
            )
        }
        composable("media") { MediaScreen(model, site, nav) }
        composable("object/{cid}?tab={tab}", arguments = listOf(intArg("cid"), strArg("tab"))) { e ->
            ObjectScreen(model, site, nav, e.arguments?.getInt("cid") ?: -1,
                Route.Tab.entries.firstOrNull { it.name == e.arguments?.getString("tab") } ?: Route.Tab.Versions)
        }
        composable("admin/{screen}", arguments = listOf(strArg("screen"))) { e ->
            AdminScreen(model, site, nav, Route.AdminScreen.entries.firstOrNull { it.name == e.arguments?.getString("screen") } ?: Route.AdminScreen.Dashboard)
        }
        composable("settings?add={add}", arguments = listOf(strArg("add"))) { e -> SettingsScreen(model, nav, e.arguments?.getString("add")?.ifBlank { null }) }
        composable("about") { AboutScreen(model.config, model.container.buildInfo, nav) }
        composable("license") { LicenseScreen(nav) }
    }
}

@Suppress("unused")
private fun AppContainer.hasSites() = sites.sites.value.isNotEmpty()
