// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.reader

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.FilterChip
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import earth.exponential.android.R
import earth.exponential.android.core.AppError
import earth.exponential.android.core.Route
import earth.exponential.android.data.CacheEntry
import earth.exponential.android.data.Site
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.EmptyState
import earth.exponential.android.ui.ErrorState
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.ListRow
import earth.exponential.android.ui.Loading
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.SectionHeader
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.rememberClasses
import earth.exponential.android.ui.theme.LocalExpColors
import earth.exponential.android.ui.theme.Tokens
import earth.exponential.client.models.Content
import kotlinx.coroutines.delay

enum class SearchSort { Relevance, Date }

/** R4 Search: as you type (300 ms, 2 characters), class filters, relevance or date, recent searches, offline. */
@Composable
fun SearchScreen(model: AppModel, site: Site, nav: Nav, initialQuery: String, initialClasses: List<String>) {
    val container = model.container
    val api = container.api(site)
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val online by container.online.collectAsStateWithLifecycle()
    val classes = rememberClasses(api, caps?.signedIn == true)
    var query by rememberSaveable { mutableStateOf(initialQuery) }
    val selected = remember { mutableStateListOf<String>().apply { addAll(initialClasses) } }
    var sort by rememberSaveable { mutableStateOf(SearchSort.Relevance) }
    var results by remember { mutableStateOf<List<Content>?>(null) }
    var offlineResults by remember { mutableStateOf<List<CacheEntry>?>(null) }
    var suggestions by remember { mutableStateOf<List<String>>(emptyList()) }
    var error by remember { mutableStateOf<AppError?>(null) }
    var busy by remember { mutableStateOf(false) }
    var recent by remember(site.id) { mutableStateOf(container.sites.recentSearches(site.id)) }
    val media = model.config.media

    LaunchedEffect(query, selected.toList(), online) {
        val q = query.trim()
        error = null
        if (q.length < 2) { results = null; offlineResults = null; suggestions = emptyList(); return@LaunchedEffect }
        delay(300)
        busy = true
        if (!online) {
            offlineResults = container.db.cache().searchOffline(site.id, q)
            results = null
        } else {
            try {
                results = api.searchContent(q, selected.joinToString(",").ifBlank { null }, 0, 50).items
                offlineResults = null
                container.sites.addRecentSearch(site.id, q)
                recent = container.sites.recentSearches(site.id)
            } catch (e: AppError.Offline) {
                offlineResults = container.db.cache().searchOffline(site.id, q)
            } catch (e: AppError) {
                error = e
            }
            if (caps?.has("search") == true) suggestions = runCatching { api.search.suggest(q) }.getOrDefault(emptyList()).filterNot { it.equals(q, true) }.take(5)
        }
        busy = false
    }

    Column(Modifier.fillMaxSize().testTag("screen_search")) {
        OutlinedTextField(
            value = query, onValueChange = { query = it },
            label = { Text(stringResource(R.string.searchHint)) },
            leadingIcon = { ExpIcon(ExpIcons.search, null) },
            trailingIcon = { if (query.isNotEmpty()) IconButton(onClick = { query = "" }) { ExpIcon(ExpIcons.close, stringResource(R.string.actionClear)) } },
            singleLine = true,
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { }),
            modifier = Modifier.fillMaxWidth().padding(Tokens.spaceLg).testTag("search_field"),
        )
        if (classes.isNotEmpty()) {
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = Tokens.spaceLg), horizontalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
                FilterChip(selected = selected.isEmpty(), onClick = { selected.clear() }, label = { Text(stringResource(R.string.searchAllClasses)) })
                classes.values.sortedBy { it.name }.forEach { c ->
                    FilterChip(selected = c.identifier in selected, onClick = {
                        if (c.identifier in selected) selected.remove(c.identifier) else selected.add(c.identifier)
                    }, label = { Text(c.name) })
                }
            }
        }
        if (results != null) {
            SingleChoiceSegmentedButtonRow(Modifier.padding(horizontal = Tokens.spaceLg, vertical = Tokens.spaceSm)) {
                SearchSort.entries.forEachIndexed { i, s ->
                    SegmentedButton(selected = sort == s, onClick = { sort = s }, shape = SegmentedButtonDefaults.itemShape(i, SearchSort.entries.size)) {
                        Text(stringResource(if (s == SearchSort.Relevance) R.string.sortRelevance else R.string.sortDate))
                    }
                }
            }
        }
        LazyColumn(Modifier.fillMaxSize()) {
            if (suggestions.isNotEmpty()) {
                items(suggestions, key = { "s-$it" }) { s -> ListRow(s, leading = { ExpIcon(ExpIcons.search, null) }, onClick = { query = s }) }
            }
            val q = query.trim()
            when {
                q.length < 2 -> {
                    if (recent.isNotEmpty()) {
                        item {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                SectionHeader(stringResource(R.string.searchRecent), Modifier.weight(1f))
                                TextButton(onClick = { container.sites.clearRecentSearches(site.id); recent = emptyList() }) { Text(stringResource(R.string.searchClearRecent)) }
                            }
                        }
                        items(recent, key = { "r-$it" }) { r -> ListRow(r, leading = { ExpIcon(ExpIcons.clock, null) }, onClick = { query = r }) }
                    }
                }
                error != null -> item { ErrorState(error!!, onRetry = { query = query.trim() + " "; query = query.trim() }) }
                busy && results == null && offlineResults == null -> item { Loading() }
                offlineResults != null -> {
                    item {
                        Text(stringResource(R.string.searchOfflineNote), style = MaterialTheme.typography.bodyMedium, color = LocalExpColors.current.textSecondary,
                            modifier = Modifier.padding(Tokens.spaceLg).semantics { liveRegion = LiveRegionMode.Polite })
                    }
                    val list = offlineResults.orEmpty()
                    if (list.isEmpty()) item { EmptyState(stringResource(R.string.emptySearch, q), ExpIcons.search) }
                    items(list, key = { "o-" + it.key }) { e ->
                        ListRow(e.title ?: "", leading = { ExpIcon(ExpIcons.offline, null) }, onClick = {
                            nav.go(e.locationId?.let { Route.LocationById(it) } ?: Route.ContentById(e.contentId ?: return@ListRow))
                        })
                    }
                }
                results != null -> {
                    val list = results.orEmpty().let { r -> if (sort == SearchSort.Date) r.sortedByDescending { it.published ?: "" } else r }
                    if (list.isEmpty()) item {
                        Text(stringResource(R.string.emptySearch, q), style = MaterialTheme.typography.bodyLarge,
                            modifier = Modifier.padding(Tokens.spaceX2xl).semantics { liveRegion = LiveRegionMode.Polite })
                    }
                    items(list, key = { it.id }) { item ->
                        ContentRow(item, media.thumbnailAlias, caps?.editorAvailable == true, container = false, onClick = {
                            nav.go(item.locationIdOrMain?.let { Route.LocationById(it) } ?: Route.ContentById(item.id))
                        })
                    }
                }
            }
        }
    }
}
