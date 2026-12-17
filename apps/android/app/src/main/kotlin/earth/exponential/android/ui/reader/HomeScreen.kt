// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.reader

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import earth.exponential.android.R
import earth.exponential.android.core.Route
import earth.exponential.android.data.Site
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.EmptyState
import earth.exponential.android.ui.ErrorState
import earth.exponential.android.ui.FreshnessBanner
import earth.exponential.android.ui.Loading
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.rememberLoad
import earth.exponential.android.ui.theme.Tokens

/** R1 Home: the site root, hero image, children as cards (spec 4). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(model: AppModel, site: Site, nav: Nav) {
    val api = model.container.api(site)
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val media = model.config.media
    val root = rememberLoad(site.id, caps?.rootNodeId, api = api) {
        val content = caps?.rootNodeId?.let { location(it) } ?: resolve("/")
        val children = content.locationIdOrMain?.let { children(it, limit = 25).items }.orEmpty()
        content to children
    }
    PullToRefreshBox(isRefreshing = root.loaded?.refreshing == true, onRefresh = root.refresh, modifier = Modifier.fillMaxSize().testTag("screen_home")) {
        val value = root.value
        val error = root.loaded?.error
        when {
            value == null && error != null -> ErrorState(error, root.refresh)
            value == null -> Loading()
            else -> {
                val (content, children) = value
                LazyVerticalGrid(
                    columns = GridCells.Adaptive(minSize = 300.dp),
                    contentPadding = PaddingValues(Tokens.spaceLg),
                    horizontalArrangement = Arrangement.spacedBy(Tokens.spaceLg),
                    verticalArrangement = Arrangement.spacedBy(Tokens.spaceLg),
                    modifier = Modifier.fillMaxSize(),
                ) {
                    item(span = { GridItemSpan(maxLineSpan) }) {
                        Column(verticalArrangement = Arrangement.spacedBy(Tokens.spaceMd)) {
                            FreshnessBanner(root.loaded?.offline == true, root.loaded?.fetchedAt)
                            Text(
                                site.name.ifBlank { content.name }, style = MaterialTheme.typography.displaySmall,
                                modifier = Modifier.semantics { heading() },
                            )
                            content.firstImage()?.let { HeroImage(it, media.imageAlias) }
                        }
                    }
                    if (children.isEmpty()) item(span = { GridItemSpan(maxLineSpan) }) { EmptyState(stringResource(R.string.emptyHome)) }
                    items(children, key = { it.id }) { child ->
                        ContentCard(child, media.thumbnailAlias, media.imageAlias) {
                            nav.go(child.locationIdOrMain?.let { Route.LocationById(it) } ?: Route.ContentById(child.id))
                        }
                    }
                }
            }
        }
    }
}
