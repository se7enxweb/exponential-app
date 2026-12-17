// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android

import androidx.compose.ui.graphics.Color
import earth.exponential.android.ui.theme.Contrast
import earth.exponential.android.ui.theme.Tokens
import org.junit.Assert.assertTrue
import org.junit.Test

/** spec 11, 12: every text pair of the tokens reaches 4.5:1; a white-label color is shifted until it does. */
class ContrastTest {
    @Test fun tokenTextPairsReach45() {
        for (t in listOf(Tokens.light, Tokens.dark)) {
            for (bg in listOf(t.background, t.surface, t.surfaceRaised)) {
                for (fg in listOf(t.textPrimary, t.textSecondary)) assertTrue("$fg on $bg", Contrast.ratio(fg, bg) >= 4.5)
                for (fg in listOf(t.success, t.danger, t.info)) assertTrue("$fg on $bg", Contrast.ratio(fg, bg) >= 4.5)
            }
        }
    }

    @Test fun aWhiteLabelColorIsMadeAccessible() {
        val yellow = Color(0xFFFFEB3B)
        assertTrue(Contrast.ratio(Contrast.ensure(yellow, Color.White), Color.White) >= 4.5)
        assertTrue(Contrast.ratio(Contrast.ensure(Color(0xFF1A1A40), Tokens.dark.background), Tokens.dark.background) >= 4.5)
    }

    @Test fun brandPrimaryIsUsableAsUiColor() {
        // spec 11: UI glyphs need 3:1; the theme shifts the brand for 4.5:1 text use
        assertTrue(Contrast.ratio(Tokens.brandPrimary, Tokens.light.background) >= 3.0)
        assertTrue(Contrast.ratio(Contrast.ensure(Tokens.brandPrimary, Tokens.light.background), Tokens.light.background) >= 4.5)
        assertTrue(Contrast.ratio(Contrast.ensure(Contrast.darkPrimary(Tokens.brandPrimary), Tokens.dark.background), Tokens.dark.background) >= 4.5)
    }
}
