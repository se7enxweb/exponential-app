// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.settings

import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.foundation.text.KeyboardOptions
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import earth.exponential.android.BuildConfig
import earth.exponential.android.R
import earth.exponential.android.core.Route
import earth.exponential.android.core.bool
import earth.exponential.android.core.get
import earth.exponential.android.core.int
import earth.exponential.android.core.str
import earth.exponential.android.data.Site
import earth.exponential.android.data.SiteProbe
import earth.exponential.android.data.ThemeMode
import earth.exponential.android.ui.AppModel
import earth.exponential.android.ui.ExpIcon
import earth.exponential.android.ui.ListRow
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.SecureScreen
import earth.exponential.android.ui.SectionHeader
import earth.exponential.android.ui.formatBytes
import earth.exponential.android.ui.icons.ExpIcons
import earth.exponential.android.ui.openUrl
import earth.exponential.android.ui.theme.LocalExpColors
import earth.exponential.android.ui.theme.Tokens
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/** S1 Settings: sites, account, appearance, language, text size, offline, data saver, help, about. */
@Composable
fun SettingsScreen(model: AppModel, nav: Nav, addUrl: String?) {
    val container = model.container
    val context = LocalContext.current
    val activity = LocalActivity.current
    val settings by container.settings.settings.collectAsStateWithLifecycle()
    val sites by container.sites.sites.collectAsStateWithLifecycle()
    val site by model.site.collectAsStateWithLifecycle()
    val caps by model.capabilities.collectAsStateWithLifecycle()
    val used by remember { container.db.cache().totalBytes() }.collectAsState(0L)
    var adding by remember { mutableStateOf(addUrl) }
    var confirmClear by remember { mutableStateOf(false) }
    var sessions by remember { mutableStateOf<List<kotlinx.serialization.json.JsonElement>?>(null) }
    val scope = rememberCoroutineScope()
    val config = model.config

    LaunchedEffect(site?.id, caps?.has("account"), caps?.signedIn) {
        val s = site ?: return@LaunchedEffect
        sessions = if (caps?.has("account") == true && caps?.signedIn == true) runCatching { container.api(s).account.sessions() }.getOrNull() else null
    }

    LazyColumn(Modifier.fillMaxSize().testTag("screen_settings"), contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = Tokens.spaceX3xl)) {
        // Sites
        item { SectionHeader(stringResource(R.string.sitesTitle)) }
        items(sites, key = { it.id }) { s ->
            ListRow(
                s.name, subtitle = s.baseUrl + if (s.id == container.sites.defaultSiteId) " · " + stringResource(R.string.siteDefault) else "",
                leading = { ExpIcon(if (s.id == site?.id) ExpIcons.check else ExpIcons.site, null) },
                trailing = {
                    Row {
                        if (sites.size > 1) {
                            IconButton(onClick = { container.sites.move(s.id, -1) }) { ExpIcon(ExpIcons.up, stringResource(R.string.a11yMoveUp)) }
                            IconButton(onClick = { container.sites.move(s.id, 1) }) { ExpIcon(ExpIcons.down, stringResource(R.string.a11yMoveDown)) }
                        }
                        TextButton(onClick = { container.sites.setDefault(s.id); model.say(R.string.siteDefault) }) { Text(stringResource(R.string.siteMakeDefault)) }
                        if (container.sites.allowUserSites && sites.size > 1) IconButton(onClick = { container.sites.remove(s.id) }) {
                            ExpIcon(ExpIcons.discard, stringResource(R.string.actionRemove) + " " + s.name)
                        }
                    }
                },
                onClick = { model.selectSite(s.id) },
            )
        }
        if (container.sites.allowUserSites) item {
            OutlinedButton(onClick = { adding = "https://" }, modifier = Modifier.padding(horizontal = Tokens.spaceLg).testTag("settings_add_site")) {
                ExpIcon(ExpIcons.create, null); Text(stringResource(R.string.actionAddSite), Modifier.padding(start = Tokens.spaceXs))
            }
        }

        // Account
        item { SectionHeader(stringResource(R.string.settingsAccount)) }
        item {
            val s = site
            if (s != null) {
                if (caps?.signedIn == true) {
                    ListRow(stringResource(R.string.signedInAs, caps?.userName ?: caps?.userLogin ?: ""), leading = { ExpIcon(ExpIcons.user, null) },
                        trailing = { TextButton(onClick = { model.signOut(s) }) { Text(stringResource(R.string.actionSignOut)) } })
                } else {
                    ListRow(stringResource(R.string.notSignedIn), leading = { ExpIcon(ExpIcons.user, null) },
                        trailing = { TextButton(onClick = { nav.go(Route.SignIn) }, modifier = Modifier.testTag("settings_signin")) { Text(stringResource(R.string.actionSignIn)) } })
                }
            }
        }
        sessions?.let { list ->
            item { Text(stringResource(R.string.accountSessions), style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(horizontal = Tokens.spaceLg)) }
            items(list, key = { it["id"].str ?: it["id"].int?.toString() ?: it.toString() }) { sess ->
                val id = sess["id"].str ?: sess["id"].int?.toString()
                ListRow(listOfNotNull(sess["label"].str, sess["browser"].str, sess["device"].str).joinToString(" · ").ifBlank { id ?: "" },
                    subtitle = listOfNotNull(sess["lastActive"].str, if (sess["current"].bool == true) stringResource(R.string.accountCurrentSession) else null).joinToString(" · "),
                    trailing = {
                        if (sess["current"].bool != true && id != null) TextButton(onClick = {
                            val s = site ?: return@TextButton
                            scope.launch { runCatching { container.api(s).account.revoke(id) }.onSuccess { sessions = sessions?.filterNot { x -> x == sess } }.onFailure { model.fail(it) } }
                        }) { Text(stringResource(R.string.accountRevoke)) }
                    })
            }
        }

        // Appearance
        item {
            SectionHeader(stringResource(R.string.settingsAppearance))
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = Tokens.spaceLg)) {
                ThemeMode.entries.forEachIndexed { i, m ->
                    SegmentedButton(selected = settings.theme == m, onClick = { container.settings.update { it.copy(theme = m) } },
                        shape = SegmentedButtonDefaults.itemShape(i, ThemeMode.entries.size), modifier = Modifier.testTag("theme_${m.name.lowercase()}"),
                        icon = { ExpIcon(when (m) { ThemeMode.System -> ExpIcons.themeSystem; ThemeMode.Light -> ExpIcons.themeLight; ThemeMode.Dark -> ExpIcons.themeDark }, null) }) {
                        Text(stringResource(when (m) { ThemeMode.System -> R.string.settingsThemeSystem; ThemeMode.Light -> R.string.settingsThemeLight; ThemeMode.Dark -> R.string.settingsThemeDark }))
                    }
                }
            }
            SwitchRow(stringResource(R.string.settingsHighContrast), settings.highContrast, "settings_high_contrast") { v -> container.settings.update { it.copy(highContrast = v) } }
            SwitchRow(stringResource(R.string.settingsDynamicColor), settings.dynamicColor, "settings_dynamic_color") { v -> container.settings.update { it.copy(dynamicColor = v) } }
        }

        // Language
        item {
            SectionHeader(stringResource(R.string.settingsLanguage))
            val options = listOf("" to stringResource(R.string.settingsLanguageSystem), "en" to "English", "de" to "Deutsch")
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = Tokens.spaceLg)) {
                options.forEachIndexed { i, (code, name) ->
                    SegmentedButton(selected = settings.language == code, shape = SegmentedButtonDefaults.itemShape(i, options.size), onClick = {
                        if (settings.language != code) {
                            container.settings.update { it.copy(language = code) }
                            activity?.recreate()
                        }
                    }) { Text(name) }
                }
            }
        }

        // Text size: follows the system; an in-app override from 85 % to 200 %
        item {
            SectionHeader(stringResource(R.string.settingsTextSize))
            var scale by remember { mutableFloatStateOf(settings.textScale) }
            val percent = (scale * 100).roundToInt()
            Text("$percent %", style = MaterialTheme.typography.bodyLarge, modifier = Modifier.padding(horizontal = Tokens.spaceLg))
            Slider(
                value = scale, onValueChange = { scale = it }, valueRange = 0.85f..2f, steps = 22,
                onValueChangeFinished = { container.settings.update { s -> s.copy(textScale = scale) } },
                modifier = Modifier.padding(horizontal = Tokens.spaceLg).testTag("settings_text_size")
                    .semantics { stateDescription = "$percent %" },
            )
        }

        // Offline
        item {
            SectionHeader(stringResource(R.string.settingsOffline))
            val limit = settings.offlineLimitMb
            Text(stringResource(R.string.settingsOfflineUsed, formatBytes(used), formatBytes(limit * 1024L * 1024L)),
                style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(horizontal = Tokens.spaceLg))
            var mb by remember { mutableFloatStateOf(limit.toFloat()) }
            Slider(mb, { mb = it }, valueRange = 50f..2048f, onValueChangeFinished = { container.settings.update { s -> s.copy(offlineLimitMb = mb.roundToInt()) } },
                modifier = Modifier.padding(horizontal = Tokens.spaceLg).semantics { stateDescription = formatBytes(mb.toLong() * 1024 * 1024) })
            OutlinedButton(onClick = { confirmClear = true }, modifier = Modifier.padding(horizontal = Tokens.spaceLg)) { Text(stringResource(R.string.settingsOfflineClear)) }
            SwitchRow(stringResource(R.string.settingsDataSaver), settings.dataSaver, "settings_data_saver") { v -> container.settings.update { it.copy(dataSaver = v) } }
            SwitchRow(stringResource(R.string.settingsPinnedWifiOnly), settings.refreshPinnedOnWifiOnly, "settings_wifi_only") { v -> container.settings.update { it.copy(refreshPinnedOnWifiOnly = v) } }
        }

        // Help & documentation (spec S2, place 2), About, licenses, source, privacy
        item {
            SectionHeader(stringResource(R.string.settingsAbout))
            ListRow(stringResource(R.string.helpAndDocs), subtitle = config.support.docsUrl, leading = { ExpIcon(ExpIcons.help, null) },
                onClick = { openUrl(context, config.support.docsUrl) }, modifier = Modifier.testTag("settings_help_docs"))
            ListRow(stringResource(R.string.aboutTitle), subtitle = stringResource(R.string.aboutVersion, container.buildInfo.version), leading = { ExpIcon(ExpIcons.about, null) },
                onClick = { nav.go(Route.About) }, modifier = Modifier.testTag("settings_about"))
            ListRow(stringResource(R.string.settingsLicenses), leading = { ExpIcon(ExpIcons.license, null) }, onClick = { nav.controller.navigate("license") })
            ListRow(stringResource(R.string.settingsSource), subtitle = config.app.sourceUrl, leading = { ExpIcon(ExpIcons.github, null) }, onClick = { openUrl(context, config.app.sourceUrl) })
            ListRow(stringResource(R.string.settingsPrivacy), leading = { ExpIcon(ExpIcons.lock, null) }, onClick = { openUrl(context, config.app.privacyUrl) })
        }
    }

    adding?.let { initial -> AddSiteDialog(model, initial) { adding = null } }
    if (confirmClear) AlertDialog(
        onDismissRequest = { confirmClear = false },
        text = { Text(stringResource(R.string.settingsOfflineClearConfirm)) },
        confirmButton = { TextButton(onClick = { confirmClear = false; scope.launch { container.httpCache.clearAll() } }) { Text(stringResource(R.string.settingsOfflineClear)) } },
        dismissButton = { TextButton(onClick = { confirmClear = false }) { Text(stringResource(R.string.actionCancel)) } },
    )
}

@Composable
private fun SwitchRow(label: String, checked: Boolean, tag: String, onChange: (Boolean) -> Unit) {
    ListRow(label, trailing = { Switch(checked, onChange, modifier = Modifier.testTag(tag).semantics { contentDescription = label }) }, onClick = { onChange(!checked) })
}

/** spec 7: the address is checked before the site is added; the messages tell the failures apart. */
@Composable
fun AddSiteDialog(model: AppModel, initial: String, onDone: () -> Unit) {
    val container = model.container
    val probe = remember { SiteProbe(container.baseHttp, BuildConfig.ALLOW_HTTP) }
    var url by remember { mutableStateOf(initial) }
    var busy by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf<SiteProbe.Result?>(null) }
    val scope = rememberCoroutineScope()
    AlertDialog(
        onDismissRequest = onDone,
        title = { Text(stringResource(R.string.siteAddTitle)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(Tokens.spaceSm)) {
                OutlinedTextField(url, { url = it; result = null }, singleLine = true, label = { Text(stringResource(R.string.siteAddHint)) },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri), modifier = Modifier.fillMaxWidth().testTag("add_site_url"))
                if (busy) CircularProgressIndicator()
                val message = when (val r = result) {
                    is SiteProbe.Result.Found -> stringResource(R.string.siteAddFound, r.name)
                    SiteProbe.Result.HttpsOnly -> stringResource(R.string.siteErrorHttps)
                    SiteProbe.Result.Unreachable -> stringResource(R.string.siteErrorUnreachable)
                    SiteProbe.Result.NotExponential -> stringResource(R.string.siteErrorNotExponential)
                    SiteProbe.Result.Disabled -> stringResource(R.string.siteErrorDisabled)
                    SiteProbe.Result.TooOld -> stringResource(R.string.siteErrorTooOld)
                    null -> null
                }
                message?.let { Text(it, modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                    color = if (result is SiteProbe.Result.Found) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            val r = result
            if (r is SiteProbe.Result.Found) Button(onClick = {
                val id = r.baseUrl.substringAfter("://").substringBefore('/').replace(Regex("[^a-zA-Z0-9]+"), "-").trim('-').lowercase()
                val site = container.sites.add(Site(id, r.name, r.baseUrl))
                model.selectSite(site.id)
                onDone()
            }, modifier = Modifier.testTag("add_site_confirm")) { Text(stringResource(R.string.actionAddSite)) }
            else Button(enabled = !busy && url.length > 3, onClick = {
                scope.launch { busy = true; result = probe.check(url); busy = false }
            }, modifier = Modifier.testTag("add_site_check")) { Text(stringResource(R.string.siteAddCheck)) }
        },
        dismissButton = { TextButton(onClick = onDone) { Text(stringResource(R.string.actionCancel)) } },
    )
}

/** The first start without any site (spec 7). */
@Composable
fun NoSitesScreen(model: AppModel) {
    var adding by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().padding(Tokens.spaceX2xl), verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally) {
        ExpIcon(ExpIcons.site, null)
        Text(stringResource(R.string.noSites), style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(Tokens.spaceLg))
        Button(onClick = { adding = true }) { Text(stringResource(R.string.actionAddSite)) }
    }
    if (adding) AddSiteDialog(model, "https://") { adding = false }
}

/** The sign-in sheet of spec 6: the site's own page in a Custom Tab; an API key as the advanced option. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SignInSheet(model: AppModel, site: Site, onDismiss: () -> Unit) {
    SecureScreen()
    val context = LocalContext.current
    val busy by model.signInBusy.collectAsStateWithLifecycle()
    val caps by model.capabilities.collectAsStateWithLifecycle()
    var apiKey by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(caps?.signedIn) { if (caps?.signedIn == true) onDismiss() }
    ModalBottomSheet(onDismissRequest = { model.cancelSignIn(); onDismiss() }) {
        Column(Modifier.fillMaxWidth().padding(Tokens.spaceX2xl).testTag("signin_sheet"), verticalArrangement = Arrangement.spacedBy(Tokens.spaceMd)) {
            Text(stringResource(R.string.signInTitle, site.name), style = MaterialTheme.typography.titleLarge)
            Text(stringResource(R.string.signInBody), style = MaterialTheme.typography.bodyMedium, color = LocalExpColors.current.textSecondary)
            Button(onClick = { model.signIn(context, site) }, enabled = !busy, modifier = Modifier.fillMaxWidth().testTag("signin_button")) {
                ExpIcon(ExpIcons.signin, null, mirror = true); Text(stringResource(R.string.actionSignIn), Modifier.padding(start = Tokens.spaceXs))
            }
            if (busy) Row(verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator()
                TextButton(onClick = { model.cancelSignIn() }) { Text(stringResource(R.string.actionCancel)) }
            }
            if (apiKey == null) TextButton(onClick = { apiKey = "" }) { Text(stringResource(R.string.signInApiKey)) }
            else {
                OutlinedTextField(apiKey ?: "", { apiKey = it }, singleLine = true, label = { Text(stringResource(R.string.signInApiKey)) },
                    placeholder = { Text(stringResource(R.string.signInApiKeyHint)) }, modifier = Modifier.fillMaxWidth())
                Button(enabled = (apiKey ?: "").startsWith("expk_"), onClick = { model.useApiKey(site, apiKey!!); onDismiss() }) { Text(stringResource(R.string.actionSave)) }
            }
        }
    }
}
