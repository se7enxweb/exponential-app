// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.editor

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.AssistChip
import androidx.compose.material3.Checkbox
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.PrimaryTabRow
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import earth.exponential.android.R
import earth.exponential.android.core.AppError
import earth.exponential.android.core.Route
import earth.exponential.android.core.arr
import earth.exponential.android.core.bool
import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.items
import earth.exponential.android.core.str
import earth.exponential.android.data.Site
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.ErrorState
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.FeatureOffCard
import earth.exponential.android.ui.ListRow
import earth.exponential.android.ui.Loading
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.reader.locationIdOrMain
import earth.exponential.android.ui.theme.LocalExpColors
import earth.exponential.android.ui.theme.Tokens
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement

/** E5 Locations, E6 Translations and E7 Versions as tabs of one object screen (spec 3.3). */
@Composable
fun ObjectScreen(model: AppModel, site: Site, nav: Nav, contentId: Int, tab: Route.Tab) {
    var selected by rememberSaveable { mutableStateOf(tab) }
    var tick by remember { mutableStateOf(0) }
    var content by remember { mutableStateOf<JsonElement?>(null) }
    var error by remember { mutableStateOf<AppError?>(null) }
    val container = model.container
    LaunchedEffect(contentId, tick) {
        error = null
        try { content = container.editor(site).readVersion(contentId, null, null) } catch (e: Throwable) { error = AppError.from(e) }
    }
    Column(Modifier.fillMaxSize().testTag("screen_object")) {
        content?.let { Text(it["name"].str ?: "", style = MaterialTheme.typography.headlineSmall, modifier = Modifier.padding(Tokens.spaceLg)) }
        PrimaryTabRow(selectedTabIndex = selected.ordinal) {
            Route.Tab.entries.forEach { t ->
                Tab(selected = selected == t, onClick = { selected = t }, modifier = Modifier.testTag("tab_${t.name.lowercase()}"), text = {
                    Text(stringResource(when (t) { Route.Tab.Versions -> R.string.actionVersions; Route.Tab.Locations -> R.string.actionLocations; Route.Tab.Translations -> R.string.actionTranslations }))
                })
            }
        }
        val c = content
        when {
            error != null && c == null -> ErrorState(error!!, onRetry = { tick++ })
            c == null -> Loading()
            else -> when (selected) {
                Route.Tab.Locations -> LocationsTab(model, site, c) { tick++ }
                Route.Tab.Translations -> TranslationsTab(model, nav, contentId, c)
                Route.Tab.Versions -> VersionsTab(model, site, nav, contentId, c)
            }
        }
    }
}

@Composable
private fun LocationsTab(model: AppModel, site: Site, content: JsonElement, reload: () -> Unit) {
    val container = model.container
    val api = container.api(site)
    val editor = container.editor(site)
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val locations = content["locations"].arr
    val mainId = content["mainLocation"]["id"].int
    var picking by remember { mutableStateOf<Pair<String, Int?>?>(null) }
    var confirmTrash by remember { mutableStateOf<Int?>(null) }
    var rights by remember { mutableStateOf<Map<Int, JsonElement>>(emptyMap()) }
    LaunchedEffect(locations.size, caps?.has("access")) {
        if (caps?.has("access") == true && locations.isNotEmpty()) {
            rights = runCatching {
                api.operations.get("access/capabilities", mapOf("nodeIds" to locations.mapNotNull { it["id"].int }.joinToString(",")))["nodes"].arr
                    .associateBy { it["nodeId"].int ?: -1 }
            }.getOrDefault(emptyMap())
        }
    }
    fun may(node: Int, right: String) = rights[node]?.let { it[right].bool ?: true } ?: true
    fun act(block: suspend () -> Unit) {
        scope.launch { runCatching { block() }.onSuccess { model.say(R.string.actionDone); reload() }.onFailure { model.fail(it) } }
    }
    LazyColumn {
        items(locations, key = { it["id"].int ?: 0 }) { loc ->
            val id = loc["id"].int ?: return@items
            val hidden = loc["hidden"].bool == true
            Column(Modifier.padding(vertical = Tokens.spaceXs)) {
                ListRow(
                    "/" + (loc["urlAlias"].str ?: loc["pathString"].str ?: "#$id").trimStart('/'),
                    subtitle = listOfNotNull(if (id == mainId) stringResource(R.string.locationsMain) else null, if (hidden) stringResource(R.string.contentHidden) else null).joinToString(" · "),
                    leading = { ExpIcon(ExpIcons.location, null) },
                )
                Row(Modifier.padding(horizontal = Tokens.spaceLg), horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
                    if (may(id, "move")) TextButton(onClick = { picking = "move" to id }) { Text(stringResource(R.string.locationsMove)) }
                    if (may(id, "hide")) TextButton(onClick = { act { if (hidden) editor.reveal(id) else editor.hide(id) } }) {
                        Text(stringResource(if (hidden) R.string.locationsReveal else R.string.locationsHide))
                    }
                    if (may(id, "remove") || may(id, "removeLocation")) TextButton(onClick = { confirmTrash = id }) { Text(stringResource(R.string.locationsTrash)) }
                }
            }
        }
        item {
            OutlinedButton(onClick = { picking = "add" to null }, modifier = Modifier.padding(Tokens.spaceLg).testTag("locations_add")) {
                ExpIcon(ExpIcons.create, null); Text(stringResource(R.string.locationsAdd), Modifier.padding(start = Tokens.spaceXs))
            }
        }
    }
    picking?.let { (what, node) ->
        ContentPickerDialog(api, caps?.rootNodeId, stringResource(if (what == "add") R.string.locationsAdd else R.string.locationsMove), allowPickHere = true,
            onPick = { c ->
                picking = null
                val parent = c.locationIdOrMain ?: return@ContentPickerDialog
                val contentId = content["id"].int ?: return@ContentPickerDialog
                act { if (what == "add") editor.addLocation(contentId, parent) else editor.move(node!!, parent) }
            }, onDismiss = { picking = null })
    }
    confirmTrash?.let { node ->
        AlertDialog(
            onDismissRequest = { confirmTrash = null },
            text = { Text(stringResource(R.string.locationsTrashConfirm)) },
            confirmButton = { TextButton(onClick = { confirmTrash = null; act { editor.trash(node) } }) { Text(stringResource(R.string.locationsTrash)) } },
            dismissButton = { TextButton(onClick = { confirmTrash = null }) { Text(stringResource(R.string.actionCancel)) } },
        )
    }
}

@Composable
private fun TranslationsTab(model: AppModel, nav: Nav, contentId: Int, content: JsonElement) {
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val have = content["languages"].arr.mapNotNull { it.str }
    val all = caps?.translations.orEmpty()
    LazyColumn {
        items(have, key = { "have-$it" }) { l ->
            ListRow(all.firstOrNull { it.first == l }?.second ?: l, subtitle = l + if (l == content["mainLanguage"].str) " · " + stringResource(R.string.translationsMain) else "",
                leading = { ExpIcon(ExpIcons.translate, null) },
                trailing = { TextButton(onClick = { nav.go(Route.Edit(contentId, null, l)) }) { Text(stringResource(R.string.actionEdit)) } })
        }
        val missing = all.filter { it.first !in have }
        if (missing.isNotEmpty()) item { earth.exponential.android.ui.SectionHeader(stringResource(R.string.translationsInto)) }
        items(missing, key = { "add-" + it.first }) { (code, name) ->
            ListRow(name, subtitle = code, leading = { ExpIcon(ExpIcons.create, null) }, onClick = { nav.go(Route.Edit(contentId, null, code)) },
                trailing = { TextButton(onClick = { nav.go(Route.Edit(contentId, null, code)) }) { Text(stringResource(R.string.translationsTranslate)) } })
        }
        item { Text(stringResource(R.string.translationsRemoveGap), style = MaterialTheme.typography.bodySmall, color = LocalExpColors.current.textSecondary, modifier = Modifier.padding(Tokens.spaceLg)) }
    }
}

@Composable
private fun VersionsTab(model: AppModel, site: Site, nav: Nav, contentId: Int, content: JsonElement) {
    val caps by model.capabilities.collectAsStateWithLifecycle()
    if (caps?.has("editorial") != true) { FeatureOffCard("rest.ini [ContentApiSettings] EnabledSetList[]=editorial"); return }
    val api = model.container.api(site)
    val scope = rememberCoroutineScope()
    var tick by remember { mutableStateOf(0) }
    var versions by remember { mutableStateOf<List<JsonElement>?>(null) }
    var error by remember { mutableStateOf<AppError?>(null) }
    val chosen = remember { mutableStateListOf<Int>() }
    var diff by remember { mutableStateOf<JsonElement?>(null) }
    LaunchedEffect(tick) {
        error = null
        try { versions = api.editorial.versions(contentId) } catch (e: Throwable) { error = AppError.from(e) }
    }
    LaunchedEffect(chosen.toList()) {
        diff = null
        if (chosen.size == 2) {
            val (a, b) = chosen.sorted()
            diff = runCatching { api.editorial.diff(contentId, a, b) }.onFailure { model.fail(it) }.getOrNull()
        }
    }
    val list = versions
    when {
        error != null && list == null -> ErrorState(error!!, onRetry = { tick++ })
        list == null -> Loading()
        else -> LazyColumn {
            item { Text(stringResource(R.string.versionsSelectTwo), style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(Tokens.spaceLg)) }
            items(list, key = { it["version"].int ?: 0 }) { v ->
                val number = v["version"].int ?: return@items
                val status = v["status"].str ?: ""
                Row(Modifier.fillMaxWidth().padding(horizontal = Tokens.spaceSm), verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(number in chosen, { on -> if (on) { if (chosen.size == 2) chosen.removeAt(0); chosen += number } else chosen -= number })
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(R.string.versionsNumber, number.toString()), style = MaterialTheme.typography.bodyLarge)
                        Text(listOfNotNull(statusLabel(status), v["modified"].str?.let { earth.exponential.android.ui.formatDate(it) },
                            v["languages"].arr.mapNotNull { it.str }.joinToString(", ").ifBlank { null }).joinToString(" · "), style = MaterialTheme.typography.bodySmall)
                    }
                    when (status) {
                        "draft", "internal_draft" -> {
                            if (v["mine"].bool != false) TextButton(onClick = { nav.go(Route.Edit(contentId, number, v["initialLanguage"].str)) }) { Text(stringResource(R.string.actionEdit)) }
                            TextButton(onClick = { scope.launch { runCatching { api.editorial.discard(contentId, number) }.onSuccess { tick++ }.onFailure { model.fail(it) } } }) {
                                Text(stringResource(R.string.editorDiscard))
                            }
                        }
                        "archived", "published" -> TextButton(onClick = {
                            scope.launch {
                                runCatching { api.editorial.createDraft(contentId, number, v["initialLanguage"].str) }
                                    .onSuccess { r -> nav.go(Route.Edit(contentId, r["version"].int, v["initialLanguage"].str)) }
                                    .onFailure { model.fail(it) }
                            }
                        }) { Text(stringResource(R.string.versionsRestore)) }
                    }
                }
            }
            diff?.let { d ->
                item { earth.exponential.android.ui.SectionHeader(stringResource(R.string.versionsCompare)) }
                items(d["fields"].items(), key = { "d-" + (it["identifier"].str ?: "") }) { f ->
                    Column(Modifier.padding(horizontal = Tokens.spaceLg, vertical = Tokens.spaceSm)) {
                        Text(f["identifier"].str ?: "", style = MaterialTheme.typography.labelLarge)
                        if (f["changed"].bool != true) Text(stringResource(R.string.versionsUnchanged), style = MaterialTheme.typography.bodySmall)
                        else WordDiff(f["from"].str ?: "", f["to"].str ?: "")
                    }
                }
            }
        }
    }
}

@Composable
private fun statusLabel(status: String): String = when (status) {
    "draft", "internal_draft" -> stringResource(R.string.statusDraft)
    "published" -> stringResource(R.string.statusPublished)
    "pending" -> stringResource(R.string.statusPending)
    "archived" -> stringResource(R.string.statusArchived)
    "rejected" -> stringResource(R.string.statusRejected)
    else -> status
}

/** Word-level difference for text (spec E7): removed words struck through, added words highlighted. */
@Composable
fun WordDiff(from: String, to: String) {
    val removed = MaterialTheme.colorScheme.errorContainer
    val added = MaterialTheme.colorScheme.primaryContainer
    val ops = remember(from, to) { wordDiff(from, to) }
    Text(buildAnnotatedString {
        for ((op, word) in ops) {
            when (op) {
                0 -> append(word)
                -1 -> withStyle(SpanStyle(textDecoration = TextDecoration.LineThrough, background = removed)) { append(word) }
                1 -> withStyle(SpanStyle(background = added)) { append(word) }
            }
            append(' ')
        }
    }, style = MaterialTheme.typography.bodyMedium)
}

/** LCS over words: 0 same, -1 removed, 1 added. */
fun wordDiff(from: String, to: String): List<Pair<Int, String>> {
    val a = from.split(Regex("\\s+")).filter { it.isNotEmpty() }.take(800)
    val b = to.split(Regex("\\s+")).filter { it.isNotEmpty() }.take(800)
    val dp = Array(a.size + 1) { IntArray(b.size + 1) }
    for (i in a.indices.reversed()) for (j in b.indices.reversed()) {
        dp[i][j] = if (a[i] == b[j]) dp[i + 1][j + 1] + 1 else maxOf(dp[i + 1][j], dp[i][j + 1])
    }
    val out = ArrayList<Pair<Int, String>>()
    var i = 0; var j = 0
    while (i < a.size && j < b.size) {
        when {
            a[i] == b[j] -> { out += 0 to a[i]; i++; j++ }
            dp[i + 1][j] >= dp[i][j + 1] -> { out += -1 to a[i]; i++ }
            else -> { out += 1 to b[j]; j++ }
        }
    }
    while (i < a.size) out += -1 to a[i++]
    while (j < b.size) out += 1 to b[j++]
    return out
}

@Suppress("unused")
@Composable
private fun Chip(text: String) = AssistChip(onClick = {}, label = { Text(text) }, modifier = Modifier.background(MaterialTheme.colorScheme.surface))
