// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.reader

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import earth.exponential.android.R
import earth.exponential.android.core.Route
import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.str
import earth.exponential.android.data.BookmarkEntity
import earth.exponential.android.data.Site
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.EmptyState
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.ListRow
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.formatBytes
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.theme.Tokens
import kotlinx.coroutines.launch

/** R5 Saved: bookmarks (local, merged with server bookmarks with the set on: server wins) and offline items. */
@Composable
fun SavedScreen(model: AppModel, site: Site, nav: Nav) {
    val container = model.container
    val api = container.api(site)
    val caps by model.capabilities.collectAsStateWithLifecycle()
    var tab by rememberSaveable { mutableStateOf(0) }
    val bookmarks by remember(site.id) { container.db.bookmarks().observe(site.id) }.collectAsState(emptyList())
    val pinned by remember(site.id) { container.offline.pinnedItems(site.id) }.collectAsState(emptyList())
    val scope = rememberCoroutineScope()

    LaunchedEffect(site.id, caps?.has("bookmarks"), caps?.signedIn) {
        if (caps?.has("bookmarks") == true && caps?.signedIn == true) {
            val server = runCatching { api.bookmarks.list() }.getOrNull() ?: return@LaunchedEffect
            for (b in server) {
                val node = b["nodeId"].int ?: continue
                if (b["kind"].str == "view") continue
                val existing = container.db.bookmarks().all(site.id).firstOrNull { it.locationId == node }
                container.db.bookmarks().put(BookmarkEntity(
                    site.id, existing?.contentId ?: -node, node, b["name"].str ?: existing?.name ?: "", existing?.classIdentifier ?: "",
                    existing?.addedAt ?: System.currentTimeMillis(), b["id"].str ?: b["id"].int?.toString(),
                ))
            }
        }
    }

    Column(Modifier.fillMaxSize().testTag("screen_saved")) {
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(Tokens.spaceLg)) {
            listOf(R.string.savedBookmarks, R.string.savedOffline).forEachIndexed { i, label ->
                SegmentedButton(selected = tab == i, onClick = { tab = i }, shape = SegmentedButtonDefaults.itemShape(i, 2)) { Text(stringResource(label)) }
            }
        }
        if (tab == 0) {
            if (bookmarks.isEmpty()) EmptyState(stringResource(R.string.emptyBookmarks), ExpIcons.bookmark)
            LazyColumn {
                items(bookmarks, key = { it.contentId }) { b ->
                    ListRow(
                        b.name, subtitle = b.classIdentifier.ifBlank { null },
                        leading = { ExpIcon(ExpIcons.bookmarked, null) },
                        trailing = {
                            TextButton(onClick = { scope.launch { container.toggleBookmark(site, b.contentId, b.locationId, b.name, b.classIdentifier, false) } }) {
                                Text(stringResource(R.string.actionRemove))
                            }
                        },
                        onClick = { nav.go(b.locationId?.let { Route.LocationById(it) } ?: Route.ContentById(b.contentId)) },
                    )
                }
            }
        } else {
            Row(Modifier.padding(horizontal = Tokens.spaceLg)) {
                OutlinedButton(onClick = {
                    scope.launch { runCatching { container.offline.refreshAll(api) }.onSuccess { model.say(R.string.offlineRefreshed) }.onFailure { model.fail(it) } }
                }, enabled = pinned.isNotEmpty()) {
                    ExpIcon(ExpIcons.refresh, null)
                    Text(stringResource(R.string.offlineRefreshAll), modifier = Modifier.padding(start = Tokens.spaceXs))
                }
            }
            if (pinned.isEmpty()) EmptyState(stringResource(R.string.emptyOffline), ExpIcons.offline)
            LazyColumn {
                items(pinned.distinctBy { it.contentId }, key = { it.key }) { e ->
                    val size = pinned.filter { it.contentId == e.contentId }.sumOf { it.bytes }
                    ListRow(
                        e.title ?: "", subtitle = formatBytes(size),
                        leading = { ExpIcon(ExpIcons.offline, null) },
                        trailing = {
                            TextButton(onClick = {
                                scope.launch { container.db.cache().setPinned(pinned.filter { it.contentId == e.contentId }.map { it.key }, false) }
                            }) { Text(stringResource(R.string.actionRemove)) }
                        },
                        onClick = { nav.go(e.locationId?.let { Route.LocationById(it) } ?: Route.ContentById(e.contentId ?: return@ListRow)) },
                    )
                }
            }
        }
    }
}
