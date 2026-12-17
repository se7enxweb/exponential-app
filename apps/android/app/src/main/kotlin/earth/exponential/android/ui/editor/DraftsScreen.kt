// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.editor

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import earth.exponential.android.R
import earth.exponential.android.core.Route
import earth.exponential.android.core.bool
import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.items
import earth.exponential.android.core.str
import earth.exponential.android.data.DraftEntity
import earth.exponential.android.data.Site
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.EmptyState
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.ListRow
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.relativeTime
import earth.exponential.android.ui.theme.Tokens
import kotlinx.coroutines.launch

/** A row of E1: a local draft or a server draft of a recently edited object. */
data class DraftRow(val draft: DraftEntity, val serverOnly: Boolean, val othersEditing: Boolean)

/** E1 My drafts: local knowledge merged with editorial.versions?status=draft (gap G3), newest first. */
@Composable
fun DraftsScreen(model: AppModel, site: Site, nav: Nav) {
    val container = model.container
    val api = container.api(site)
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val local by remember(site.id) { container.db.drafts().observe(site.id) }.collectAsState(emptyList())
    var server by remember { mutableStateOf<List<DraftRow>>(emptyList()) }
    var editing by remember { mutableStateOf<Set<Int>>(emptySet()) }
    val scope = rememberCoroutineScope()

    LaunchedEffect(local.mapNotNull { it.contentId }.toSet(), caps?.has("editorial")) {
        if (caps?.has("editorial") != true) return@LaunchedEffect
        val ids = local.mapNotNull { it.contentId }.distinct().take(20)
        val rows = ArrayList<DraftRow>()
        val others = HashSet<Int>()
        for (id in ids) {
            runCatching { api.editorial.versions(id, "draft") }.getOrNull()?.forEach { v ->
                val version = v["version"].int ?: return@forEach
                if (v["mine"].bool == false) return@forEach
                if (local.any { it.contentId == id && it.version == version }) return@forEach
                val base = local.first { it.contentId == id }
                rows += DraftRow(base.copy(localId = "$id", version = version, modified = System.currentTimeMillis(), language = v["initialLanguage"].str ?: base.language), serverOnly = true, othersEditing = false)
            }
            runCatching { api.editorial.editing(id) }.getOrNull()?.let { e ->
                if ((e["drafts"].items().ifEmpty { e.items() }).any { it["mine"].bool == false }) others += id
            }
        }
        server = rows
        editing = others
    }

    val rows = (local.map { DraftRow(it, false, it.contentId in editing) } + server).sortedByDescending { it.draft.modified }
    Column(Modifier.fillMaxSize().testTag("screen_drafts")) {
        if (rows.isEmpty()) EmptyState(stringResource(R.string.emptyDrafts), ExpIcons.drafts)
        LazyColumn {
            items(rows, key = { it.draft.localId + "/" + it.draft.version + "/" + it.serverOnly }) { row ->
                val d = row.draft
                val discardLabel = stringResource(R.string.editorDiscard)
                val discard: () -> Unit = {
                    scope.launch {
                        val id = d.contentId
                        val v = d.version
                        if (id != null && v != null) runCatching { container.editor(site).discard(id, v) }.recoverCatching { api.editorial.discard(id, v) }
                        container.db.drafts().remove(site.id, d.localId)
                    }
                }
                val state = rememberSwipeToDismissBoxState(confirmValueChange = { value ->
                    if (value == SwipeToDismissBoxValue.EndToStart) { discard(); true } else false
                })
                SwipeToDismissBox(
                    state = state, enableDismissFromStartToEnd = false,
                    backgroundContent = {
                        Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.errorContainer).padding(horizontal = Tokens.spaceLg), contentAlignment = Alignment.CenterEnd) {
                            ExpIcon(ExpIcons.discard, discardLabel)
                        }
                    },
                ) {
                    val badges = listOfNotNull(
                        if (d.pendingSave) stringResource(R.string.editorPendingSave) else null,
                        if (d.localOnly) stringResource(R.string.editorLocalOnly) else null,
                        if (row.othersEditing) stringResource(R.string.draftsOthersEditing) else null,
                    )
                    Box(Modifier.background(MaterialTheme.colorScheme.surface).semantics {
                        customActions = listOf(CustomAccessibilityAction(discardLabel) { discard(); true })
                    }) {
                        ListRow(
                            title = d.name,
                            subtitle = (listOfNotNull(d.classIdentifier, d.language, relativeTime(d.modified)) + badges).joinToString(" · "),
                            leading = { ExpIcon(if (d.pendingSave || d.localOnly) ExpIcons.offline else ExpIcons.drafts, null) },
                            onClick = {
                                if (d.contentId == null) nav.editLocal(d.localId)
                                else nav.go(Route.Edit(d.contentId, d.version, d.language))
                            },
                        )
                    }
                }
            }
        }
    }
}

