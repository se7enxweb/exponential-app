// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.admin

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import earth.exponential.android.R
import earth.exponential.android.core.AppError
import earth.exponential.android.core.Route
import earth.exponential.android.core.arr
import earth.exponential.android.core.bool
import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.items
import earth.exponential.android.core.long
import earth.exponential.android.core.str
import earth.exponential.android.data.AdminService
import earth.exponential.android.data.Capabilities
import earth.exponential.android.data.Site
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.EmptyState
import earth.exponential.android.ui.ErrorState
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.FeatureOffCard
import earth.exponential.android.ui.ListRow
import earth.exponential.android.ui.Loading
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.SecureScreen
import earth.exponential.android.ui.SectionHeader
import earth.exponential.android.ui.copyText
import earth.exponential.android.ui.formatBytes
import earth.exponential.android.ui.formatDate
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.editor.ContentPickerDialog
import earth.exponential.android.ui.editor.WordDiff
import earth.exponential.android.ui.reader.locationIdOrMain
import earth.exponential.android.ui.theme.LocalExpColors
import earth.exponential.android.ui.theme.Tokens
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

private const val SET_SETTING = "rest.ini [ContentApiSettings] EnabledSetList[]="

/** A1–A6 (spec 4, Admin); a screen whose set is off explains the setting (spec 15). */
@Composable
fun AdminScreen(model: AppModel, site: Site, nav: Nav, screen: Route.AdminScreen) {
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val c = caps ?: Capabilities()
    Column(Modifier.fillMaxSize().testTag("screen_admin_${screen.name.lowercase()}")) {
        when (screen) {
            Route.AdminScreen.Dashboard -> Dashboard(model, site, nav, c)
            Route.AdminScreen.Approvals -> if (c.has("editorial")) Approvals(model, site) else FeatureOffCard(SET_SETTING + "editorial")
            Route.AdminScreen.Notifications -> if (c.has("notifications")) Notifications(model, site) else FeatureOffCard(SET_SETTING + "notifications")
            Route.AdminScreen.Users -> if (c.has("users")) Users(model, site) else FeatureOffCard(SET_SETTING + "users")
            Route.AdminScreen.Cache -> if (c.has("cache")) Cache(model, site, c) else FeatureOffCard(SET_SETTING + "cache")
            Route.AdminScreen.System -> SystemScreen(model, site, c)
        }
    }
}

/** Loads one feature-set answer with a retry; [tick] reloads. */
@Composable
private fun rememberJson(vararg keys: Any?, block: suspend () -> JsonElement): Triple<JsonElement?, AppError?, () -> Unit> {
    var tick by remember { mutableStateOf(0) }
    var value by remember(*keys) { mutableStateOf<JsonElement?>(null) }
    var error by remember(*keys) { mutableStateOf<AppError?>(null) }
    LaunchedEffect(*keys, tick) {
        error = null
        try { value = block() } catch (e: Throwable) { error = AppError.from(e) }
    }
    return Triple(value, error) { tick++ }
}

private data class Tile(val title: Int, val value: String, val icon: ImageVector, val route: Route?, val ok: Boolean? = null)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Dashboard(model: AppModel, site: Site, nav: Nav, caps: Capabilities) {
    val admin = model.container.api(site).admin
    var tiles by remember { mutableStateOf<List<Tile>?>(null) }
    var refreshing by remember { mutableStateOf(false) }
    var tick by remember { mutableStateOf(0) }
    val healthOk = stringResource(R.string.healthOk)
    val healthProblem = stringResource(R.string.healthProblem)
    LaunchedEffect(tick, caps) {
        while (true) {
            refreshing = true
            val list = ArrayList<Tile>()
            if (caps.has("health")) runCatching { admin.healthStatus() }.getOrNull()?.let {
                val ok = AdminService.healthOk(it)
                list += Tile(R.string.dashboardHealth, if (ok == false) healthProblem else healthOk, ExpIcons.system, Route.Admin(Route.AdminScreen.System), ok)
            }
            if (caps.has("editorial")) runCatching { admin.inbox() }.getOrNull()?.let {
                list += Tile(R.string.dashboardWaiting, (it["waitingForMe"].int ?: it.items().size).toString(), ExpIcons.approvals, Route.Admin(Route.AdminScreen.Approvals))
            }
            if (caps.has("notifications")) runCatching { admin.unreadCount() }.getOrNull()?.let {
                list += Tile(R.string.dashboardUnread, it.toString(), ExpIcons.notifications, Route.Admin(Route.AdminScreen.Notifications))
            }
            if (caps.has("analytics")) {
                runCatching { admin.publishing(7) }.getOrNull()?.let { list += Tile(R.string.dashboardPublished, AdminService.publishedTotal(it).toString(), ExpIcons.publish, null) }
                runCatching { admin.popular(3) }.getOrNull()?.let { p ->
                    list += Tile(R.string.dashboardPopular, p.items().mapNotNull { it["name"].str ?: it["title"].str }.take(3).joinToString(", ").ifBlank { "–" }, ExpIcons.users, null)
                }
            }
            if (caps.has("cache")) runCatching { admin.cacheStatus() }.getOrNull()?.let {
                list += Tile(R.string.dashboardCache, it["http"]["state"].str ?: it["status"].str ?: (it.items().size.toString()), ExpIcons.cache, Route.Admin(Route.AdminScreen.Cache))
            }
            tiles = list
            refreshing = false
            delay(60_000) // spec A1: every 60 s while visible
        }
    }
    PullToRefreshBox(isRefreshing = refreshing && tiles != null, onRefresh = { tick++ }) {
        val t = tiles
        when {
            t == null -> Loading()
            t.isEmpty() -> FeatureOffCard(SET_SETTING + "health")
            else -> LazyVerticalGrid(GridCells.Adaptive(220.dp), contentPadding = PaddingValues(Tokens.spaceLg),
                horizontalArrangement = Arrangement.spacedBy(Tokens.spaceMd), verticalArrangement = Arrangement.spacedBy(Tokens.spaceMd)) {
                items(t, key = { it.title }) { tile ->
                    val title = stringResource(tile.title)
                    Card(onClick = { tile.route?.let(nav::go) }, enabled = tile.route != null,
                        modifier = Modifier.fillMaxWidth().semantics(mergeDescendants = true) { contentDescription = "$title: ${tile.value}" }) {
                        Column(Modifier.padding(Tokens.spaceLg).heightIn(min = 88.dp), verticalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                ExpIcon(if (tile.ok == false) ExpIcons.warning else tile.icon, null)
                                Text(title, style = MaterialTheme.typography.labelLarge, modifier = Modifier.padding(start = Tokens.spaceSm))
                            }
                            Text(tile.value, style = MaterialTheme.typography.titleLarge,
                                color = when (tile.ok) { true -> LocalExpColors.current.success; false -> LocalExpColors.current.danger; else -> MaterialTheme.colorScheme.onSurface })
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Approvals(model: AppModel, site: Site) {
    val api = model.container.api(site)
    val scope = rememberCoroutineScope()
    val (inbox, error, reload) = rememberJson(site.id) { api.admin.inbox() }
    var open by remember { mutableStateOf<JsonElement?>(null) }
    when {
        inbox == null && error != null -> ErrorState(error, reload)
        inbox == null -> Loading()
        else -> {
            val items = inbox.items().sortedByDescending { if (it["isApprover"].bool == true || it["waitingForMe"].bool == true) 1 else 0 }
            if (items.isEmpty()) EmptyState(stringResource(R.string.emptyApprovals), ExpIcons.approvals)
            LazyColumn {
                items(items, key = { it["id"].int ?: 0 }) { item ->
                    ListRow(
                        item["name"].str ?: item["title"].str ?: item["content"]["name"].str ?: "#${item["objectId"].int}",
                        subtitle = listOfNotNull(item["state"].str, item["created"].str?.let { formatDate(it) }, item["version"].int?.let { stringResource(R.string.versionsNumber, it.toString()) }).joinToString(" · "),
                        leading = { ExpIcon(ExpIcons.approvals, null) },
                        onClick = { open = item },
                    )
                }
            }
        }
    }
    open?.let { item ->
        var comment by remember { mutableStateOf("") }
        val id = item["id"].int ?: return
        val objectId = item["objectId"].int
        val version = item["version"].int
        val (diff, _, _) = rememberJson(id) {
            if (objectId != null && version != null && version > 1) api.editorial.diff(objectId, version - 1, version) else JsonObject(emptyMap())
        }
        fun decide(block: suspend () -> Unit) {
            scope.launch { runCatching { block() }.onSuccess { model.say(R.string.approvalsDone); open = null; reload() }.onFailure { model.fail(it) } }
        }
        AlertDialog(
            onDismissRequest = { open = null },
            title = { Text(item["name"].str ?: item["content"]["name"].str ?: "#$objectId") },
            text = {
                LazyColumn(Modifier.heightIn(max = 420.dp)) {
                    items(diff["fields"].items().filter { it["changed"].bool == true }, key = { it["identifier"].str ?: "" }) { f ->
                        Text(f["identifier"].str ?: "", style = MaterialTheme.typography.labelLarge)
                        WordDiff(f["from"].str ?: "", f["to"].str ?: "")
                    }
                    items(item["messages"].arr, key = { it.toString().hashCode() }) { m -> Text("${m["author"].str ?: ""}: ${m["text"].str ?: ""}", style = MaterialTheme.typography.bodySmall) }
                    item {
                        OutlinedTextField(comment, { comment = it }, label = { Text(stringResource(R.string.approvalsCommentHint)) }, modifier = Modifier.fillMaxWidth())
                    }
                }
            },
            confirmButton = {
                Row(horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
                    TextButton(onClick = { decide { api.admin.reject(id, comment.ifBlank { null }) } }) { Text(stringResource(R.string.approvalsReject)) }
                    Button(onClick = { decide { api.admin.approve(id, comment.ifBlank { null }) } }) { Text(stringResource(R.string.approvalsApprove)) }
                }
            },
            dismissButton = {
                TextButton(enabled = comment.isNotBlank(), onClick = { decide { api.admin.comment(id, comment) } }) { Text(stringResource(R.string.approvalsComment)) }
            },
        )
    }
}

@Composable
private fun Notifications(model: AppModel, site: Site) {
    val api = model.container.api(site)
    val scope = rememberCoroutineScope()
    var unreadOnly by remember { mutableStateOf(false) }
    var prefs by remember { mutableStateOf(false) }
    val (list, error, reload) = rememberJson(site.id, unreadOnly) { api.admin.notifications(unreadOnly) }
    fun act(block: suspend () -> Unit) { scope.launch { runCatching { block() }.onSuccess { reload(); model.refreshUnread() }.onFailure { model.fail(it) } } }
    Row(Modifier.padding(Tokens.spaceLg), horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm), verticalAlignment = Alignment.CenterVertically) {
        FilterChip(unreadOnly, { unreadOnly = !unreadOnly }, label = { Text(stringResource(R.string.notificationsUnreadOnly)) })
        TextButton(onClick = { act { api.admin.markAllRead() } }) { Text(stringResource(R.string.notificationsMarkAllRead)) }
        TextButton(onClick = { prefs = !prefs }) { Text(stringResource(R.string.notificationsPreferences)) }
    }
    if (prefs) {
        NotificationPreferences(model, site)
        return
    }
    when {
        list == null && error != null -> ErrorState(error, reload)
        list == null -> Loading()
        else -> {
            val items = list.items()
            if (items.isEmpty()) EmptyState(stringResource(R.string.emptyNotifications), ExpIcons.notifications)
            LazyColumn {
                items(items, key = { it["id"].int ?: 0 }) { n ->
                    val id = n["id"].int ?: return@items
                    val unread = n["read"].bool == false || n["state"].str == "unread"
                    ListRow(
                        n["title"].str ?: n["subject"].str ?: n["type"].str ?: "",
                        subtitle = listOfNotNull(n["body"].str ?: n["text"].str, n["created"].str?.let { formatDate(it) }).joinToString(" · "),
                        leading = { ExpIcon(if (unread) ExpIcons.notifications else ExpIcons.check, null) },
                        trailing = {
                            Row {
                                if (unread) TextButton(onClick = { act { api.admin.markRead(id) } }) { Text(stringResource(R.string.notificationsMarkRead)) }
                                TextButton(onClick = { act { api.admin.dismiss(id) } }) { Text(stringResource(R.string.notificationsDismiss)) }
                            }
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun NotificationPreferences(model: AppModel, site: Site) {
    val api = model.container.api(site)
    val scope = rememberCoroutineScope()
    val (prefs, error, reload) = rememberJson(site.id) { api.admin.preferences() }
    when {
        prefs == null && error != null -> ErrorState(error, reload)
        prefs == null -> Loading()
        else -> LazyColumn {
            items(prefs["types"].arr.ifEmpty { prefs.items() }, key = { it["type"].str ?: it.toString() }) { t ->
                val type = t["type"].str ?: return@items
                SectionHeader(t["name"].str ?: type)
                t["channels"].arr.forEach { ch ->
                    val channel = ch["channel"].str ?: ch.str ?: return@forEach
                    ListRow(channel, trailing = {
                        Switch(ch["enabled"].bool ?: true, { on ->
                            scope.launch { runCatching { api.admin.setPreference(type, channel, on) }.onSuccess { reload() }.onFailure { model.fail(it) } }
                        })
                    })
                }
            }
        }
    }
}

/** A4: read-only user search and profile card; personal data is not stored offline (spec 16). */
@Composable
private fun Users(model: AppModel, site: Site) {
    SecureScreen()
    val api = model.container.api(site)
    var query by remember { mutableStateOf("") }
    var debounced by remember { mutableStateOf("") }
    var showGroups by remember { mutableStateOf(false) }
    var profile by remember { mutableStateOf<Int?>(null) }
    LaunchedEffect(query) { delay(300); debounced = query }
    OutlinedTextField(query, { query = it }, singleLine = true, label = { Text(stringResource(R.string.usersSearchHint)) },
        leadingIcon = { ExpIcon(ExpIcons.search, null) }, modifier = Modifier.fillMaxWidth().padding(Tokens.spaceLg))
    FilterChip(showGroups, { showGroups = !showGroups }, label = { Text(stringResource(R.string.usersGroups)) }, modifier = Modifier.padding(horizontal = Tokens.spaceLg))
    val (list, error, reload) = rememberJson(site.id, debounced, showGroups) { if (showGroups) api.admin.groups() else api.admin.users(debounced) }
    when {
        list == null && error != null -> ErrorState(error, reload)
        list == null -> Loading()
        else -> LazyColumn {
            items(list.items(), key = { it["id"].int ?: it.toString().hashCode() }) { u ->
                ListRow(
                    u["name"].str ?: u["login"].str ?: "#${u["id"].int}",
                    subtitle = listOfNotNull(u["login"].str, if (u["enabled"].bool == false) stringResource(R.string.usersDisabled) else null).joinToString(" · "),
                    leading = { ExpIcon(if (showGroups) ExpIcons.group else ExpIcons.user, null) },
                    onClick = if (!showGroups) ({ profile = u["id"].int }) else null,
                )
            }
        }
    }
    profile?.let { id ->
        val (user, err, _) = rememberJson(id) { api.admin.user(id) }
        AlertDialog(
            onDismissRequest = { profile = null },
            confirmButton = { TextButton(onClick = { profile = null }) { Text(stringResource(R.string.actionClose)) } },
            title = { Text(user["name"].str ?: "#$id") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(Tokens.spaceXs)) {
                    if (user == null && err != null) Text(earth.exponential.android.ui.errorText(err))
                    user?.let { u ->
                        listOfNotNull(
                            u["login"].str, u["email"].str,
                            stringResource(if (u["enabled"].bool == false) R.string.usersDisabled else R.string.usersEnabled),
                            u["lastLogin"].str?.let { formatDate(it) },
                            u["groups"].arr.mapNotNull { it["name"].str ?: it.str }.joinToString(", ").ifBlank { null },
                        ).forEach { Text(it) }
                    }
                }
            },
        )
    }
}

/** A5: status, and purges with a confirmation that names exactly what goes. */
@Composable
private fun Cache(model: AppModel, site: Site, caps: Capabilities) {
    val api = model.container.api(site)
    val scope = rememberCoroutineScope()
    val (status, error, reload) = rememberJson(site.id) { api.admin.cacheStatus() }
    var confirm by remember { mutableStateOf<Triple<String, List<String>, Boolean>?>(null) }
    var subtreePick by remember { mutableStateOf(false) }
    var tags by remember { mutableStateOf("") }
    val allText = stringResource(R.string.cachePurgeAll)
    LazyColumn(contentPadding = PaddingValues(Tokens.spaceLg), verticalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
        item {
            when {
                status == null && error != null -> ErrorState(error, reload)
                status == null -> Loading()
                else -> Card(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(Tokens.spaceLg)) {
                        (status as? JsonObject)?.forEach { (k, v) ->
                            Text("$k: " + (v.str ?: v["state"].str ?: v["size"].long?.let { formatBytes(it) } ?: v.toString().take(120)), style = MaterialTheme.typography.bodyMedium)
                        }
                    }
                }
            }
        }
        item { OutlinedButton(onClick = { confirm = Triple(allText, emptyList(), true) }, modifier = Modifier.fillMaxWidth()) { Text(allText) } }
        item { OutlinedButton(onClick = { subtreePick = true }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(R.string.cachePurgeSubtree)) } }
        item {
            OutlinedTextField(tags, { tags = it }, label = { Text(stringResource(R.string.cachePurgeTagsHint)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
            OutlinedButton(enabled = tags.isNotBlank(), onClick = {
                val list = tags.split(',', ' ').map { it.trim() }.filter { it.isNotEmpty() }
                confirm = Triple(list.joinToString(", "), list, false)
            }) { Text(stringResource(R.string.cachePurgeTags)) }
        }
    }
    if (subtreePick) ContentPickerDialog(api, caps.rootNodeId, stringResource(R.string.cachePurgeSubtree), allowPickHere = true,
        onPick = { c -> subtreePick = false; c.locationIdOrMain?.let { confirm = Triple(c.name + " (p$it)", listOf("p$it"), false) } },
        onDismiss = { subtreePick = false })
    confirm?.let { (what, list, all) ->
        AlertDialog(
            onDismissRequest = { confirm = null },
            text = { Text(stringResource(R.string.cachePurgeConfirm, what)) },
            confirmButton = {
                TextButton(onClick = {
                    confirm = null
                    scope.launch { runCatching { api.admin.purge(list, all) }.onSuccess { model.say(R.string.cachePurged); reload() }.onFailure { model.fail(it) } }
                }) { Text(stringResource(R.string.actionOk)) }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text(stringResource(R.string.actionCancel)) } },
        )
    }
}

/** A6: health checks, versions, schema hash, feature sets, siteaccess and languages; a diagnostic summary to copy. */
@Composable
private fun SystemScreen(model: AppModel, site: Site, caps: Capabilities) {
    val api = model.container.api(site)
    val context = LocalContext.current
    val (version, vError, reloadV) = rememberJson(site.id) { api.admin.version() }
    val (health, _, _) = rememberJson(site.id, caps.has("health")) { if (caps.has("health")) api.admin.healthStatus() else JsonObject(emptyMap()) }
    val none = stringResource(R.string.systemNone)
    LazyColumn(contentPadding = PaddingValues(bottom = Tokens.spaceX3xl)) {
        item { SectionHeader(stringResource(R.string.navSystem)) }
        if (version == null && vError != null) item { ErrorState(vError, reloadV) }
        version?.let { v ->
            item { ListRow(stringResource(R.string.systemVersion), subtitle = v["kernel"].str) }
            item { ListRow(stringResource(R.string.systemApi), subtitle = v["api"].int?.toString()) }
            item { ListRow(stringResource(R.string.systemSchema), subtitle = v["schemaHash"].str) }
        }
        item { ListRow(stringResource(R.string.systemSiteaccess), subtitle = caps.siteaccess ?: version["siteaccess"].str) }
        item { ListRow(stringResource(R.string.systemLanguages), subtitle = caps.languages.joinToString(", ").ifBlank { none }) }
        item { ListRow(stringResource(R.string.systemFeatureSets), subtitle = caps.featureSets.sorted().joinToString(", ").ifBlank { none }) }
        item { SectionHeader(stringResource(R.string.systemChecks)) }
        if (!caps.has("health")) item { FeatureOffCard(SET_SETTING + "health") }
        items(health["checks"].arr, key = { it["name"].str ?: it.toString() }) { check ->
            val ok = check["ok"].bool ?: (check["status"].str == "ok")
            ListRow(check["name"].str ?: "", subtitle = check["message"].str,
                leading = { ExpIcon(if (ok) ExpIcons.success else ExpIcons.error, stringResource(if (ok) R.string.healthOk else R.string.healthProblem)) })
        }
        item {
            OutlinedButton(onClick = {
                copyText(context, AdminService.diagnosticSummary(site, version, health, caps.featureSets, model.container.buildInfo.version))
                model.say(R.string.systemCopied)
            }, modifier = Modifier.padding(Tokens.spaceLg).testTag("system_copy")) {
                ExpIcon(ExpIcons.copy, null); Text(stringResource(R.string.systemCopy), Modifier.padding(start = Tokens.spaceXs))
            }
        }
    }
}
