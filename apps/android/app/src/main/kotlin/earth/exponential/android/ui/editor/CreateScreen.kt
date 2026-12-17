// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.editor

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import earth.exponential.android.R
import earth.exponential.android.core.AppError
import earth.exponential.android.core.arr
import earth.exponential.android.core.get
import earth.exponential.android.core.str
import earth.exponential.android.data.DraftEntity
import earth.exponential.android.data.Site
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.ErrorState
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.ListRow
import earth.exponential.android.ui.Loading
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.SectionHeader
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.reader.locationIdOrMain
import earth.exponential.android.ui.theme.Tokens
import earth.exponential.client.models.ContentClass
import kotlinx.coroutines.launch
import java.util.UUID

/** E2 Create: 1. parent (tree or recent), 2. class (those the user may create there), 3. language; then E3. */
@Composable
fun CreateScreen(model: AppModel, site: Site, nav: Nav, parent: Int?, classIdentifier: String?) {
    val container = model.container
    val api = container.api(site)
    val caps by model.capabilities.collectAsStateWithLifecycle()
    var parentId by rememberSaveable { mutableStateOf(parent) }
    var parentName by rememberSaveable { mutableStateOf<String?>(null) }
    var picking by remember { mutableStateOf(false) }
    var classes by remember { mutableStateOf<List<ContentClass>?>(null) }
    var error by remember { mutableStateOf<AppError?>(null) }
    var chosenClass by rememberSaveable { mutableStateOf(classIdentifier) }
    val scope = rememberCoroutineScope()
    val recent = remember(site.id) { container.sites.recentParents(site.id) }
    val languages = caps?.languages.orEmpty()

    LaunchedEffect(parentId) {
        val p = parentId ?: return@LaunchedEffect
        error = null
        classes = null
        try {
            if (parentName == null) parentName = runCatching { api.location(p).name }.getOrNull()
            val all = api.classes().items
            val allowed: Set<String>? = if (caps?.has("access") == true) runCatching {
                api.operations.get("access/capabilities", mapOf("nodeIds" to p.toString()))["nodes"].arr.firstOrNull()?.get("createClasses").arr.mapNotNull { it.str }.toSet()
            }.getOrNull() else null
            classes = all.filter { allowed == null || it.identifier in allowed }.sortedBy { it.name }
        } catch (e: Throwable) {
            error = AppError.from(e)
        }
    }

    fun start(cls: ContentClass, language: String?) {
        val p = parentId ?: return
        scope.launch {
            container.sites.addRecentParent(site.id, p, parentName ?: "#$p")
            val localId = "new-" + UUID.randomUUID()
            container.saveDraftLocally(DraftEntity(
                siteId = site.id, localId = localId, contentId = null, version = null, language = language, classIdentifier = cls.identifier,
                name = cls.name, modified = System.currentTimeMillis(), parentLocationId = p, remoteId = "app-" + UUID.randomUUID(), formJson = "{}",
            ))
            nav.editLocal(localId)
        }
    }

    var languageFor by remember { mutableStateOf<ContentClass?>(null) }
    LaunchedEffect(classes, chosenClass) {
        val c = chosenClass ?: return@LaunchedEffect
        classes?.firstOrNull { it.identifier == c }?.let { if (languages.size > 1) languageFor = it else start(it, languages.firstOrNull()) }
    }

    LazyColumn(Modifier.fillMaxSize().testTag("screen_create")) {
        item { SectionHeader(stringResource(R.string.editorPickParent)) }
        item {
            ListRow(
                parentName ?: parentId?.let { "#$it" } ?: stringResource(R.string.editorPickParent),
                leading = { ExpIcon(ExpIcons.folder, null) },
                trailing = { OutlinedButton(onClick = { picking = true }, modifier = Modifier.testTag("create_pick_parent")) { Text(stringResource(R.string.mediaChooseFolder)) } },
            )
        }
        if (parentId == null && recent.isNotEmpty()) {
            items(recent, key = { "recent-" + it.first }) { (id, name) ->
                ListRow(name, leading = { ExpIcon(ExpIcons.clock, null) }, onClick = { parentId = id; parentName = name })
            }
        }
        if (parentId != null) {
            item { SectionHeader(stringResource(R.string.editorPickClass)) }
            when {
                error != null -> item { ErrorState(error!!, onRetry = { val p = parentId; parentId = null; parentId = p }) }
                classes == null -> item { Loading() }
                else -> items(classes!!, key = { it.identifier }) { cls ->
                    ListRow(cls.name, subtitle = cls.description, leading = { ExpIcon(ExpIcons.create, null) }, onClick = {
                        if (languages.size > 1) languageFor = cls else start(cls, languages.firstOrNull())
                    })
                }
            }
        }
        languageFor?.let { cls ->
            item { SectionHeader(stringResource(R.string.editorLanguage)) }
            items(languages, key = { "lang-$it" }) { l ->
                val name = caps?.translations?.firstOrNull { it.first == l }?.second ?: l
                ListRow(name, leading = { ExpIcon(ExpIcons.translate, null) }, onClick = { start(cls, l) })
            }
        }
    }

    if (picking) ContentPickerDialog(api, caps?.rootNodeId, stringResource(R.string.editorPickParent), allowPickHere = true,
        onPick = { c -> picking = false; parentId = c.locationIdOrMain; parentName = c.name },
        onDismiss = { picking = false })
}

@Suppress("unused")
@Composable
private fun CreateHint() = Column(Modifier.padding(Tokens.spaceLg)) { Text("", style = MaterialTheme.typography.bodySmall, modifier = Modifier.semantics { heading() }) }
