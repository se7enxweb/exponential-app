// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** doc.exponential.earth in three places (spec S2): About, Settings > Help & documentation, the overflow menu. */
@RunWith(AndroidJUnit4::class)
class ShellTest {
    @get:Rule val rule = createAndroidComposeRule<MainActivity>()

    @Test fun overflowMenuLeadsWithTheDocumentation() {
        rule.onNodeWithTag("overflow_menu").performClick()
        rule.onNode(hasTestTag("menu_documentation") and hasText("Exponential Documentation")).assertIsDisplayed()
        rule.onNodeWithTag("menu_about").assertIsDisplayed()
    }

    @Test fun settingsHasHelpAndDocumentation() {
        rule.onNodeWithTag("overflow_menu").performClick()
        Espresso.pressBack()
        rule.onNodeWithTag("nav_settings").performClick()
        rule.onNodeWithTag("screen_settings").performScrollToNode(hasTestTag("settings_help_docs"))
        rule.onNode(hasTestTag("settings_help_docs") and hasText("Help & documentation")).assertIsDisplayed()
        rule.onNodeWithTag("screen_settings").performScrollToNode(hasTestTag("settings_about"))
        rule.onNodeWithTag("settings_about").performClick()
        rule.onNodeWithTag("screen_about").performScrollToNode(hasTestTag("about_link_docs"))
        rule.onNodeWithTag("about_link_docs").assertIsDisplayed()
    }

    @Test fun aboutFromTheAppMenu() {
        rule.onNodeWithTag("overflow_menu").performClick()
        rule.onNodeWithTag("menu_about").performClick()
        rule.onNodeWithTag("screen_about").assertIsDisplayed()
    }
}
