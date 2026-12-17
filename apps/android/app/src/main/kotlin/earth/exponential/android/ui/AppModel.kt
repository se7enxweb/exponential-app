// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui

import android.content.Context
import androidx.browser.customtabs.CustomTabsIntent
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import earth.exponential.android.AppContainer
import earth.exponential.android.core.AppError
import earth.exponential.android.core.Route
import earth.exponential.android.data.AppMode
import earth.exponential.android.data.Capabilities
import earth.exponential.android.data.Site
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/** Messages the shell shows as a snackbar (a live region). */
sealed class UiMessage {
    data class Text(val resId: Int, val arg: String? = null) : UiMessage()
    data class Error(val error: AppError) : UiMessage()
}

/** The app shell state: current site, its capabilities, the mode (spec 2) and sign-in (spec 6). */
class AppModel(val container: AppContainer) : ViewModel() {
    val config = container.config

    val site: StateFlow<Site?> = combine(container.sites.sites, container.sites.currentId) { list, id ->
        list.firstOrNull { it.id == id } ?: list.firstOrNull()
    }.stateIn(viewModelScope, SharingStarted.Eagerly, container.sites.current)

    val capabilities: StateFlow<Capabilities?> = combine(site, container.capabilities) { s, caps -> s?.let { caps[it.id] } }
        .stateIn(viewModelScope, SharingStarted.Eagerly, null)

    val modes: StateFlow<List<AppMode>> = capabilities.map { (it ?: Capabilities()).modes(config.modes) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, listOf(AppMode.Reader))

    private val modeState = MutableStateFlow(AppMode.Reader)
    val mode: StateFlow<AppMode> = modeState.asStateFlow()

    private val messageFlow = MutableSharedFlow<UiMessage>(extraBufferCapacity = 8)
    val messages = messageFlow.asSharedFlow()

    private val unread = MutableStateFlow<Int?>(null)
    val unreadCount: StateFlow<Int?> = unread.asStateFlow()

    private val signingIn = MutableStateFlow(false)
    val signInBusy: StateFlow<Boolean> = signingIn.asStateFlow()

    private var pollJob: Job? = null

    init {
        viewModelScope.launch {
            site.collect { s -> if (s != null) refresh(s, force = false) }
        }
        viewModelScope.launch {
            container.sessions.revision.collect { site.value?.let { refresh(it, force = true) } }
        }
        viewModelScope.launch {
            while (isActive) {
                delay(30 * 60_000L)
                site.value?.let { refresh(it, force = true) }
            }
        }
        viewModelScope.launch {
            modes.collect { list ->
                val s = site.value ?: return@collect
                val last = container.sites.lastMode(s.id)?.let { n -> AppMode.entries.firstOrNull { it.name == n } }
                modeState.value = when {
                    modeState.value in list -> modeState.value
                    last != null && last in list -> last
                    else -> AppMode.Reader
                }
                startPolling()
            }
        }
    }

    suspend fun refresh(site: Site, force: Boolean) {
        container.discover(site, force)
    }

    fun refreshNow() {
        viewModelScope.launch { site.value?.let { refresh(it, true) } }
    }

    fun setMode(mode: AppMode) {
        if (mode !in modes.value) return
        modeState.value = mode
        site.value?.let { container.sites.setLastMode(it.id, mode.name) }
    }

    fun selectSite(id: String) {
        container.sites.select(id)
    }

    fun say(resId: Int, arg: String? = null) {
        messageFlow.tryEmit(UiMessage.Text(resId, arg))
    }

    fun fail(error: Throwable) {
        messageFlow.tryEmit(UiMessage.Error(AppError.from(error)))
    }

    /** A3: unread count every 5 minutes in the foreground (spec A3, gap G7). */
    private fun startPolling() {
        pollJob?.cancel()
        val caps = capabilities.value ?: return
        if (!caps.has("notifications") || !caps.signedIn) { unread.value = null; return }
        val s = site.value ?: return
        pollJob = viewModelScope.launch {
            while (isActive) {
                unread.value = runCatching { container.api(s).admin.unreadCount() }.getOrNull() ?: unread.value
                delay(5 * 60_000L)
            }
        }
    }

    fun refreshUnread() {
        val s = site.value ?: return
        viewModelScope.launch { unread.value = runCatching { container.api(s).admin.unreadCount() }.getOrNull() ?: unread.value }
    }

    // --- Sign-in (spec 6) ---------------------------------------------------------------------------------------------

    /** Opens the site's own sign-in page in a Custom Tab (never an embedded web view). */
    fun signIn(context: Context, site: Site) {
        val url = container.sessions.begin(site)
        signingIn.value = true
        runCatching { CustomTabsIntent.Builder().setShowTitle(true).build().launchUrl(context, android.net.Uri.parse(url)) }
            .onFailure { openUrl(context, url, external = true) }
    }

    fun completeSignIn(callback: Route.OAuthCallback) {
        val s = site.value ?: return
        viewModelScope.launch {
            try {
                container.sessions.complete(s, callback.code, callback.state, callback.error)
                refresh(s, force = true)
                val caps = capabilities.value
                say(earth.exponential.android.R.string.signedInAs, caps?.userName ?: caps?.userLogin ?: "")
            } catch (e: Throwable) {
                fail(e)
            } finally {
                signingIn.value = false
            }
        }
    }

    fun cancelSignIn() {
        signingIn.value = false
    }

    fun useApiKey(site: Site, key: String) {
        container.sessions.useApiKey(site, key)
        viewModelScope.launch { refresh(site, force = true) }
    }

    /** spec 6 sign-out: the server session ends too with set `account`; the site's private cache goes (spec 8). */
    fun signOut(site: Site) {
        viewModelScope.launch {
            val caps = container.capabilities.value[site.id]
            if (caps?.has("account") == true) runCatching { container.api(site).account.revokeCurrent() }
            container.sessions.signOut(site.id)
            container.httpCache.clearPrivate(site.id)
            refresh(site, force = true)
            setMode(AppMode.Reader)
        }
    }
}
