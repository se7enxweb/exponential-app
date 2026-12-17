// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import earth.exponential.android.data.Loaded
import earth.exponential.android.data.SiteApi
import earth.exponential.client.models.ContentClass

/** A screen's data with stale-while-revalidate (spec 8) and a refresh action (pull to refresh). */
class LoadState<T>(val loaded: Loaded<T>?, val refresh: () -> Unit) {
    val value: T? get() = loaded?.value
    val loading: Boolean get() = loaded == null || loaded.refreshing
}

@Composable
fun <T> rememberLoad(vararg keys: Any?, api: SiteApi, block: suspend SiteApi.() -> T): LoadState<T> {
    var tick by remember(*keys) { mutableIntStateOf(0) }
    var state by remember(*keys) { mutableStateOf<Loaded<T>?>(null) }
    LaunchedEffect(*keys, tick) {
        api.load(block).collect { next ->
            // keep what is shown while refreshing; never replace content with nothing
            state = if (next.value == null && state?.value != null) state!!.copy(error = next.error, refreshing = false, offline = next.error is earth.exponential.android.core.AppError.Offline) else next
        }
    }
    return LoadState(state) { state = state?.copy(refreshing = true); tick++ }
}

/** The class contracts of a site (names, order, datatypes); empty for anonymous readers (gap G14). */
@Composable
fun rememberClasses(api: SiteApi, signedIn: Boolean): Map<String, ContentClass> {
    val state = rememberLoad(api.site.id, signedIn, api = api) {
        if (!signedIn) emptyList() else classes().items
    }
    return remember(state.value) { state.value.orEmpty().associateBy { it.identifier } }
}
