// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.reader

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import earth.exponential.android.R
import earth.exponential.android.core.FieldCodec
import earth.exponential.android.core.Route
import earth.exponential.android.data.Site
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.ErrorState
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.FreshnessBanner
import earth.exponential.android.ui.Loading
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.ReadingColumn
import earth.exponential.android.ui.SectionHeader
import earth.exponential.android.ui.formatDate
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.openUrl
import earth.exponential.android.ui.rememberClasses
import earth.exponential.android.ui.rememberLoad
import earth.exponential.android.ui.shareText
import earth.exponential.android.ui.theme.LocalExpColors
import earth.exponential.android.ui.theme.Tokens
import earth.exponential.client.models.Content
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import androidx.compose.ui.graphics.vector.ImageVector

/** R3 Content: title, meta line, the fields in class order through their renderers, actions, children. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ContentScreen(
    model: AppModel,
    site: Site,
    nav: Nav,
    locationId: Int? = null,
    contentId: Int? = null,
    alias: String? = null,
    embedded: Boolean = false,
) {
    val container = model.container
    val api = container.api(site)
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val classes = rememberClasses(api, caps?.signedIn == true)
    var lang by rememberSaveable(locationId, contentId, alias) { mutableStateOf<String?>(null) }
    val media = model.config.media
    val state = rememberLoad(site.id, locationId, contentId, alias, lang, api = api) {
        val content = when {
            locationId != null -> location(locationId, lang)
            contentId != null -> content(contentId, lang)
            else -> resolve(alias ?: "/", lang)
        }
        val loc = content.locationIdOrMain
        val children = if (loc != null) runCatching { children(loc, limit = 25) }.getOrNull() else null
        content to children
    }
    var gallery by remember { mutableStateOf<Int?>(null) }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    PullToRefreshBox(isRefreshing = state.loaded?.refreshing == true, onRefresh = state.refresh, modifier = Modifier.fillMaxSize().testTag("screen_content")) {
        val value = state.value
        val error = state.loaded?.error
        when {
            value == null && error != null -> ErrorState(error, state.refresh)
            value == null -> Loading()
            else -> {
                val (content, children) = value
                val bookmarked by remember(site.id, content.id) { container.db.bookmarks().isBookmarked(site.id, content.id).map { it > 0 } }.collectAsState(false)
                val pinned by remember(site.id, content.id) { container.offline.pinnedIds(site.id).map { content.id in it } }.collectAsState(false)
                val images = remember(content) { content.allImages() }
                val cls = classes[content.classIdentifier]
                val fields = remember(content, cls) { orderedFields(content, cls) }
                fun onLink(url: String) {
                    val path = Route.sitePath(url, listOf(site.baseUrl)) ?: url.takeIf { it.startsWith("/") }
                    if (path != null) nav.go(Route.Path(path)) else openUrl(context, url)
                }
                ReadingColumn {
                    LazyColumn(Modifier.fillMaxSize(), contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = Tokens.spaceX3xl)) {
                        item {
                            FreshnessBanner(state.loaded?.offline == true, state.loaded?.fetchedAt)
                            Column(Modifier.padding(Tokens.spaceLg), verticalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
                                Text(content.name, style = MaterialTheme.typography.headlineLarge, modifier = Modifier.semantics { heading() }.testTag("content_title"))
                                Text(
                                    listOfNotNull(content.className, formatDate(content.published)?.let { context.getString(R.string.contentPublished, it) },
                                        content.languages.takeIf { it.size > 1 }?.joinToString(", ")).joinToString(" · "),
                                    style = MaterialTheme.typography.bodySmall, color = LocalExpColors.current.textSecondary,
                                )
                                if (caps?.editorAvailable == true && content.location?.hidden == true) HiddenBadge()
                            }
                            Actions(
                                content, bookmarked, pinned, caps?.editorAvailable == true, model.config.features.share, model.config.features.offline,
                                onShare = { shareText(context, content.url ?: site.baseUrl, content.name) },
                                onBookmark = { scope.launch { container.toggleBookmark(site, content.id, content.locationIdOrMain, content.name, content.classIdentifier, !bookmarked) } },
                                onBrowser = { content.url?.let { openUrl(context, it, external = true) } },
                                onOffline = {
                                    scope.launch {
                                        runCatching { if (pinned) container.offline.unpin(site.id, content) else container.offline.pin(api, content) }
                                            .onSuccess { model.say(if (pinned) R.string.offlineRemoved else R.string.offlineSaved) }
                                            .onFailure { model.fail(it) }
                                    }
                                },
                                languages = content.languages, language = content.language, onLanguage = { lang = it },
                                onEdit = { nav.go(Route.Edit(content.id, null, content.language)) },
                                onVersions = { nav.go(Route.ObjectTab(content.id, Route.Tab.Versions)) },
                                onLocations = { nav.go(Route.ObjectTab(content.id, Route.Tab.Locations)) },
                            )
                            HorizontalDivider()
                        }
                        items(fields, key = { it.first }) { (identifier, shape) ->
                            Box(Modifier.padding(horizontal = Tokens.spaceLg, vertical = Tokens.spaceSm)) {
                                FieldView(
                                    label = cls?.fields?.firstOrNull { it.identifier == identifier }?.name ?: FieldShapes.humanize(identifier),
                                    shape = shape,
                                    onLink = ::onLink,
                                    onOpenRef = { r -> nav.go(r.mainLocationId?.let { Route.LocationById(it) } ?: Route.ContentById(r.id)) },
                                    onImage = { img -> gallery = images.indexOf(img).coerceAtLeast(0) },
                                    onTag = { w -> nav.go(Route.Search(w, emptyList())) },
                                    imageAlias = media.imageAlias,
                                )
                            }
                        }
                        val kids = children?.items.orEmpty()
                        if (kids.isNotEmpty()) {
                            item { SectionHeader(stringResource(R.string.contentChildren)) }
                            items(kids, key = { "child-" + it.id }) { child ->
                                ContentRow(child, media.thumbnailAlias, caps?.editorAvailable == true, container = false, onClick = {
                                    nav.go(child.locationIdOrMain?.let { Route.LocationById(it) } ?: Route.ContentById(child.id))
                                })
                            }
                            if ((children?.total ?: 0) > kids.size) item {
                                OutlinedButton(onClick = { nav.go(Route.Browse(content.locationIdOrMain)) }, modifier = Modifier.padding(Tokens.spaceLg)) {
                                    Text(stringResource(R.string.contentShowAll, children!!.total.toString()))
                                }
                            }
                        }
                    }
                }
                gallery?.let { start -> if (images.isNotEmpty()) ImageGallery(images, start) { gallery = null } }
            }
        }
    }
}

/** The fields to show: class order when the contract is readable, else the answer's key order (gap G14). */
fun orderedFields(content: Content, cls: earth.exponential.client.models.ContentClass?): List<Pair<String, FieldShape>> {
    val order = cls?.fields?.map { it.identifier } ?: content.fields.keys.toList()
    val datatypes = cls?.fields?.associate { it.identifier to it.datatype }.orEmpty()
    return order.mapNotNull { id ->
        if (id in FieldCodec.readerHiddenIdentifiers) return@mapNotNull null
        val shape = FieldShapes.shape(content.fields[id], datatypes[id]) ?: return@mapNotNull null
        if ((id == "title" || id == "name") && shape is FieldShape.Text && shape.text == content.name) return@mapNotNull null
        id to shape
    }
}

@Composable
private fun Actions(
    content: Content,
    bookmarked: Boolean,
    pinned: Boolean,
    editor: Boolean,
    share: Boolean,
    offline: Boolean,
    onShare: () -> Unit,
    onBookmark: () -> Unit,
    onBrowser: () -> Unit,
    onOffline: () -> Unit,
    languages: List<String>,
    language: String,
    onLanguage: (String) -> Unit,
    onEdit: () -> Unit,
    onVersions: () -> Unit,
    onLocations: () -> Unit,
) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = Tokens.spaceSm), horizontalArrangement = Arrangement.spacedBy(Tokens.spaceXs)) {
        if (share && content.url != null) ActionButton(ExpIcons.share, stringResource(R.string.actionShare), "action_share", onShare)
        ActionButton(if (bookmarked) ExpIcons.bookmarked else ExpIcons.bookmark,
            stringResource(if (bookmarked) R.string.actionRemoveBookmark else R.string.actionBookmark), "action_bookmark", onBookmark)
        if (content.url != null) ActionButton(ExpIcons.openExternal, stringResource(R.string.actionOpenInBrowser), "action_browser", onBrowser)
        if (offline) ActionButton(if (pinned) ExpIcons.offline else ExpIcons.download,
            stringResource(if (pinned) R.string.actionRemoveOffline else R.string.actionSaveOffline), "action_offline", onOffline)
        if (languages.size > 1) {
            var open by remember { mutableStateOf(false) }
            Box {
                ActionButton(ExpIcons.translate, stringResource(R.string.contentLanguage) + ": " + language, "action_language") { open = true }
                DropdownMenu(open, onDismissRequest = { open = false }) {
                    languages.forEach { l -> DropdownMenuItem(text = { Text(l) }, onClick = { open = false; onLanguage(l) }) }
                }
            }
        }
        if (editor) {
            ActionButton(ExpIcons.edit, stringResource(R.string.actionEdit), "action_edit", onEdit)
            ActionButton(ExpIcons.versions, stringResource(R.string.actionVersions), "action_versions", onVersions)
            ActionButton(ExpIcons.location, stringResource(R.string.actionLocations), "action_locations", onLocations)
        }
    }
}

@Composable
private fun ActionButton(icon: ImageVector, label: String, tag: String, onClick: () -> Unit) {
    androidx.compose.material3.TextButton(onClick = onClick, modifier = Modifier.testTag(tag)) {
        ExpIcon(icon, null)
        Text(label, modifier = Modifier.padding(start = Tokens.spaceXs))
    }
}

