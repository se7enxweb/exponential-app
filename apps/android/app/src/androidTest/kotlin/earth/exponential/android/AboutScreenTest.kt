// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android

import android.app.Activity
import android.app.Instrumentation
import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.DeviceConfigurationOverride
import androidx.compose.ui.test.FontScale
import androidx.compose.ui.test.Locales
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.text.intl.LocaleList
import androidx.navigation.compose.rememberNavController
import androidx.test.espresso.intent.Intents
import androidx.test.espresso.intent.Intents.intended
import androidx.test.espresso.intent.Intents.intending
import androidx.test.espresso.intent.matcher.IntentMatchers.hasAction
import androidx.test.espresso.intent.matcher.IntentMatchers.hasData
import androidx.test.ext.junit.runners.AndroidJUnit4
import earth.exponential.android.core.AppConfig
import earth.exponential.android.core.BuildInfo
import earth.exponential.android.data.Settings
import earth.exponential.android.ui.Nav
import earth.exponential.android.ui.settings.AboutScreen
import earth.exponential.android.ui.theme.ExpTheme
import org.hamcrest.Matchers.allOf
import androidx.test.espresso.intent.matcher.IntentMatchers.anyIntent
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * The required test of spec S2 (parity matrix M): S2 with the default configuration shows links to
 * https://doc.exponential.earth, https://se7enxweb.github.io/exponential-app/ and
 * https://se7enxweb.github.io/exponential-app/web/; doc.exponential.earth leads the Documentation section.
 */
@RunWith(AndroidJUnit4::class)
class AboutScreenTest {
    @get:Rule val rule = createAndroidComposeRule<ComponentActivity>()

    private val build = BuildInfo(version = "0.1.0", line = "0.1", branch = "main", commit = "a1b2c3d", tag = null,
        released = "2026-12-16", buildDate = "2026-12-16T15:04:05Z", contributors = listOf("7x"))

    private fun show(settings: Settings = Settings(), wrap: (@androidx.compose.runtime.Composable (@androidx.compose.runtime.Composable () -> Unit) -> Unit)? = null) {
        rule.setContent {
            val content: @androidx.compose.runtime.Composable () -> Unit = {
                ExpTheme(settings, null, null) {
                    val controller = rememberNavController()
                    AboutScreen(AppConfig(), build, Nav(controller, {}, {}, {}))
                }
            }
            if (wrap != null) wrap(content) else content()
        }
    }

    private fun scrollTo(tag: String) = rule.onNodeWithTag("screen_about").performScrollToNode(hasTestTag(tag))

    @Test fun showsTheRequiredLinks() {
        show()
        scrollTo("about_link_docs")
        rule.onNode(hasTestTag("about_link_docs") and hasText("https://doc.exponential.earth")).assertIsDisplayed()
        scrollTo("about_link_flutter_web")
        rule.onNode(hasTestTag("about_link_flutter_web") and hasText("https://se7enxweb.github.io/exponential-app/")).assertIsDisplayed()
        scrollTo("about_link_web_app")
        rule.onNode(hasTestTag("about_link_web_app") and hasText("https://se7enxweb.github.io/exponential-app/web/")).assertIsDisplayed()
        scrollTo("about_link_web_about")
        rule.onNode(hasTestTag("about_link_web_about") and hasText("https://se7enxweb.github.io/exponential-app/web/about")).assertIsDisplayed()
    }

    @Test fun documentationLeadsUnderTheVersion() {
        show()
        scrollTo("about_link_docs")
        rule.onNodeWithText("doc.exponential.earth — Documentation").assertIsDisplayed()
        val version = rule.onNodeWithTag("about_version").getBoundsInRoot()
        val docs = rule.onNodeWithTag("about_link_docs").getBoundsInRoot()
        val headless = rule.onNodeWithTag("about_link_headless").getBoundsInRoot()
        assertTrue(version.bottom <= docs.top)
        assertTrue(docs.bottom <= headless.top)
        rule.onNodeWithTag("about_built_on").assertIsDisplayed()
        rule.onNodeWithText("Development build").assertIsDisplayed()
    }

    @Test fun theDocumentationLinkOpensTheBrowser() {
        Intents.init()
        try {
            intending(anyIntent()).respondWith(Instrumentation.ActivityResult(Activity.RESULT_OK, null))
            show()
            scrollTo("about_link_docs")
            rule.onNodeWithTag("about_link_docs").performClick()
            intended(allOf(hasAction(Intent.ACTION_VIEW), hasData("https://doc.exponential.earth")))
        } finally {
            Intents.release()
        }
    }

    @Test fun germanHeadings() {
        show { content -> DeviceConfigurationOverride(DeviceConfigurationOverride.Locales(LocaleList("de-DE"))) { content() } }
        scrollTo("about_link_docs")
        rule.onNodeWithText("Dokumentation").assertIsDisplayed()
        scrollTo("about_link_flutter_web")
        rule.onNodeWithText("Online ausprobieren").assertIsDisplayed()
    }

    @Test fun textAt200PercentAndDarkHighContrastKeepEveryLink() {
        show(Settings(theme = earth.exponential.android.data.ThemeMode.Dark, highContrast = true)) { content ->
            DeviceConfigurationOverride(DeviceConfigurationOverride.FontScale(2f)) { content() }
        }
        for (tag in listOf("about_link_docs", "about_link_flutter_web", "about_link_web_app", "about_copyright")) {
            scrollTo(tag)
            rule.onNodeWithTag(tag).assertIsDisplayed()
        }
    }
}
