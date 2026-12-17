// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.reader

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.VerticalDivider
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import earth.exponential.android.R
import earth.exponential.android.core.Route
import earth.exponential.android.data.Site
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.EmptyState
import earth.exponential.android.ui.ErrorState
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.FreshnessBanner
import earth.exponential.android.ui.Loading
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.rememberClasses
import earth.exponential.android.ui.rememberLoad
import earth.exponential.android.ui.theme.Tokens
import earth.exponential.client.apis.ContentApi
import earth.exponential.client.models.Content
import kotlinx.coroutines.launch

enum class BrowseSort { Default, Name, Published }

/** R2 Browse: children of a location, 25 a page, sortable, with a breadcrumb; list/detail on wide screens. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BrowseScreen(model: AppModel, site: Site, nav: Nav, locationId: Int?, wide: Boolean) {
    val api = model.container.api(site)
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val classes = rememberClasses(api, caps?.signedIn == true)
    var sort by rememberSaveable { mutableStateOf(BrowseSort.Default) }
    var selected by rememberSaveable(locationId) { mutableStateOf<Int?>(null) }
    val media = model.config.media
    val state = rememberLoad(site.id, locationId, sort, caps?.rootNodeId, api = api) {
        val loc = locationId ?: caps?.rootNodeId
        val here = if (loc != null) location(loc) else resolve("/")
        val id = here.locationIdOrMain ?: 2
        val (s, o) = when (sort) {
            BrowseSort.Default -> null to null
            BrowseSort.Name -> ContentApi.SortListChildren.NAME to ContentApi.OrderListChildren.ASC
            BrowseSort.Published -> ContentApi.SortListChildren.PUBLISHED to ContentApi.OrderListChildren.DESC
        }
        Triple(here, children(id, 0, 25, s, o), Pair(s, o))
    }
    val extra = remember(locationId, sort) { mutableStateListOf<Content>() }
    var loadingMore by remember(locationId, sort) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val listState = rememberLazyListState()

    val value = state.value
    val total = value?.second?.total ?: 0
    val items = (value?.second?.items.orEmpty() + extra).distinctBy { it.id }
    val nearEnd by remember { derivedStateOf { (listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0) >= listState.layoutInfo.totalItemsCount - 5 } }
    LaunchedEffect(nearEnd, items.size, total) {
        if (nearEnd && value != null && items.size < total && !loadingMore) {
            loadingMore = true
            val id = value.first.locationIdOrMain ?: return@LaunchedEffect
            runCatching { api.children(id, items.size, 25, value.third.first, value.third.second) }
                .onSuccess { page -> extra.addAll(page.items) }
            loadingMore = false
        }
    }

    fun open(item: Content) {
        val loc = item.locationIdOrMain
        if (wide) selected = loc ?: item.id else nav.go(loc?.let { Route.LocationById(it) } ?: Route.ContentById(item.id))
    }

    val list: @Composable (Modifier) -> Unit = { modifier ->
        PullToRefreshBox(isRefreshing = state.loaded?.refreshing == true, onRefresh = { extra.clear(); state.refresh() }, modifier = modifier.testTag("screen_browse")) {
            val error = state.loaded?.error
            when {
                value == null && error != null -> ErrorState(error, state.refresh)
                value == null -> Loading()
                else -> LazyColumn(state = listState, modifier = Modifier.fillMaxSize()) {
                    item {
                        FreshnessBanner(state.loaded?.offline == true, state.loaded?.fetchedAt)
                        Breadcrumb(api = model.container.api(site), here = value.first, rootId = caps?.rootNodeId) { nav.go(Route.Browse(it)) }
                        Row(Modifier.fillMaxWidth().padding(horizontal = Tokens.spaceLg), verticalAlignment = Alignment.CenterVertically) {
                            Text(value.first.name, style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f).semantics { heading() })
                            SortMenu(sort) { sort = it }
                        }
                        TextButton(onClick = { open(value.first) }, modifier = Modifier.padding(horizontal = Tokens.spaceSm)) {
                            Text(stringResource(R.string.browseOpenThis))
                        }
                        HorizontalDivider()
                    }
                    if (items.isEmpty()) item { EmptyState(stringResource(R.string.emptyChildren)) }
                    items(items, key = { it.id }) { child ->
                        val isContainer = classes[child.classIdentifier]?.container ?: false
                        ContentRow(
                            child, media.thumbnailAlias, showHidden = caps?.editorAvailable == true, container = isContainer,
                            onClick = { if (isContainer && !wide) nav.go(Route.Browse(child.locationIdOrMain)) else open(child) },
                            onBrowse = if (isContainer) ({ nav.go(Route.Browse(child.locationIdOrMain)) }) else null,
                        )
                    }
                    if (loadingMore) item { Loading() }
                }
            }
        }
    }

    if (wide) {
        Row(Modifier.fillMaxSize()) {
            list(Modifier.weight(0.42f).fillMaxHeight())
            VerticalDivider()
            Box(Modifier.weight(0.58f).fillMaxHeight()) {
                val sel = selected
                if (sel == null) EmptyState(stringResource(R.string.browseSelectHint), ExpIcons.browse)
                else ContentScreen(model, site, nav, locationId = sel, embedded = true)
            }
        }
    } else list(Modifier.fillMaxSize())
}

@Composable
private fun SortMenu(sort: BrowseSort, onSort: (BrowseSort) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        TextButton(onClick = { open = true }) {
            ExpIcon(ExpIcons.sort, null)
            Text(
                stringResource(when (sort) { BrowseSort.Default -> R.string.sortDefault; BrowseSort.Name -> R.string.sortName; BrowseSort.Published -> R.string.sortPublished }),
                modifier = Modifier.padding(start = Tokens.spaceXs),
            )
        }
        DropdownMenu(open, onDismissRequest = { open = false }) {
            BrowseSort.entries.forEach { s ->
                DropdownMenuItem(
                    text = { Text(stringResource(when (s) { BrowseSort.Default -> R.string.sortDefault; BrowseSort.Name -> R.string.sortName; BrowseSort.Published -> R.string.sortPublished })) },
                    leadingIcon = { if (s == sort) ExpIcon(ExpIcons.check, null) },
                    onClick = { open = false; onSort(s) },
                )
            }
        }
    }
}

/** The breadcrumb from the location's pathString (spec R2); each ancestor read from the cache or the API. */
@Composable
fun Breadcrumb(api: earth.exponential.android.data.SiteApi, here: Content, rootId: Int?, onOpen: (Int) -> Unit) {
    val path = here.location?.pathString ?: return
    val ids = path.split('/').mapNotNull { it.toIntOrNull() }.dropWhile { it != (rootId ?: 2) }.dropLast(1)
    if (ids.isEmpty()) return
    val names = remember(path) { mutableStateListOf<Pair<Int, String>>() }
    LaunchedEffect(path) {
        names.clear()
        for (id in ids) names += id to (runCatching { api.location(id).name }.getOrNull() ?: "…")
    }
    val label = stringResource(R.string.breadcrumbLabel)
    Row(
        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = Tokens.spaceSm)
            .semantics { contentDescription = label + ": " + names.joinToString(" › ") { it.second } },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        names.forEach { (id, name) ->
            TextButton(onClick = { onOpen(id) }) { Text(name, maxLines = 1) }
            ExpIcon(ExpIcons.chevron, null, mirror = true)
        }
    }
}

