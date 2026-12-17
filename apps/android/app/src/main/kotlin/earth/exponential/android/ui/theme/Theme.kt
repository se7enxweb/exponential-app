// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.ui.theme

import android.os.Build
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import earth.exponential.android.data.Settings
import earth.exponential.android.data.ThemeMode
import kotlin.math.max
import kotlin.math.min

/** WCAG contrast and the tone shift of spec 11: lighten or darken a brand color until it reaches the ratio. */
object Contrast {
    fun ratio(a: Color, b: Color): Double {
        val l1 = a.luminance().toDouble()
        val l2 = b.luminance().toDouble()
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    fun ensure(color: Color, background: Color, target: Double = 4.5): Color {
        if (ratio(color, background) >= target) return color
        val towardWhite = background.luminance() < 0.5f
        var c = color
        repeat(40) {
            c = if (towardWhite) lerp(c, Color.White, 0.06f) else lerp(c, Color.Black, 0.06f)
            if (ratio(c, background) >= target) return c
        }
        return if (towardWhite) Color.White else Color.Black
    }

    fun lerp(a: Color, b: Color, t: Float) = Color(
        red = a.red + (b.red - a.red) * t, green = a.green + (b.green - a.green) * t,
        blue = a.blue + (b.blue - a.blue) * t, alpha = 1f,
    )

    /** spec 11: the dark primary is the brand primary lightened by 45 % toward white, then the contrast rule. */
    fun darkPrimary(brand: Color): Color = lerp(brand, Color.White, 0.45f)

    fun parse(hex: String?, fallback: Color): Color = runCatching {
        val h = hex!!.trim().removePrefix("#")
        Color(("FF" + h.takeLast(6)).toLong(16))
    }.getOrDefault(fallback)
}

/** The semantic colors Material 3 has no slot for (success, warning, info). */
data class ExpColors(val success: Color, val warning: Color, val danger: Color, val info: Color, val textSecondary: Color, val border: Color)

val LocalExpColors = staticCompositionLocalOf {
    ExpColors(Tokens.light.success, Tokens.light.warning, Tokens.light.danger, Tokens.light.info, Tokens.light.textSecondary, Tokens.light.border)
}

private fun tokenScheme(dark: Boolean, primary: Color, secondary: Color, highContrast: Boolean): ColorScheme {
    val t = if (dark) Tokens.dark else Tokens.light
    val bg = if (highContrast) (if (dark) Color.Black else Color.White) else t.background
    val text = if (highContrast) (if (dark) Color.White else Color.Black) else t.textPrimary
    val textSecondary = if (highContrast) text else t.textSecondary
    val p = Contrast.ensure(if (dark) Contrast.darkPrimary(primary) else primary, bg, if (highContrast) 7.0 else 4.5)
    val s = Contrast.ensure(if (dark) Contrast.darkPrimary(secondary) else secondary, bg, if (highContrast) 7.0 else 4.5)
    val onP = if (Contrast.ratio(Color.White, p) >= Contrast.ratio(Color.Black, p)) Color.White else Color.Black
    val onS = if (Contrast.ratio(Color.White, s) >= Contrast.ratio(Color.Black, s)) Color.White else Color.Black
    val surface = if (highContrast) bg else t.surface
    val base = if (dark) darkColorScheme() else lightColorScheme()
    return base.copy(
        primary = p, onPrimary = onP,
        primaryContainer = if (highContrast) bg else Contrast.lerp(p, bg, if (dark) 0.7f else 0.85f), onPrimaryContainer = text,
        secondary = s, onSecondary = onS,
        secondaryContainer = if (highContrast) bg else Contrast.lerp(s, bg, if (dark) 0.75f else 0.88f), onSecondaryContainer = text,
        tertiary = s, onTertiary = onS,
        background = bg, onBackground = text,
        surface = bg, onSurface = text,
        surfaceVariant = surface, onSurfaceVariant = textSecondary,
        surfaceContainerLowest = bg,
        surfaceContainerLow = surface,
        surfaceContainer = surface,
        surfaceContainerHigh = if (highContrast) bg else t.surfaceSunken,
        surfaceContainerHighest = if (highContrast) bg else t.surfaceSunken,
        outline = if (highContrast) text else t.border,
        outlineVariant = if (highContrast) text else t.border,
        error = Contrast.ensure(t.danger, bg), onError = if (dark) Color.Black else Color.White,
        inverseSurface = text, inverseOnSurface = bg, inversePrimary = Contrast.ensure(primary, text),
    )
}

private fun typography(scaleReading: Boolean = false): Typography {
    fun s(t: TokenType) = TextStyle(fontSize = t.fontSize, lineHeight = t.lineHeightSp, fontWeight = t.fontWeight)
    return Typography(
        displayLarge = s(Tokens.display), displayMedium = s(Tokens.display), displaySmall = s(Tokens.title1),
        headlineLarge = s(Tokens.title1), headlineMedium = s(Tokens.title2), headlineSmall = s(Tokens.title3),
        titleLarge = s(Tokens.title2), titleMedium = s(Tokens.headline), titleSmall = s(Tokens.subhead).copy(fontWeight = Tokens.headline.fontWeight),
        bodyLarge = s(if (scaleReading) Tokens.reading else Tokens.body), bodyMedium = s(Tokens.callout), bodySmall = s(Tokens.footnote),
        labelLarge = s(Tokens.subhead).copy(fontWeight = Tokens.headline.fontWeight), labelMedium = s(Tokens.footnote), labelSmall = s(Tokens.caption),
    )
}

/** Reading style of rich text (spec 11: reading 18/28). */
val ReadingStyle: TextStyle get() = TextStyle(fontSize = Tokens.reading.fontSize, lineHeight = Tokens.reading.lineHeightSp)

/**
 * The app theme: Material 3 with the token colors. With dynamic color (Android 12+) the neutrals follow the
 * wallpaper while primary and secondary stay the brand's; high contrast uses pure black/white and 7:1 accents.
 */
@Composable
fun ExpTheme(settings: Settings, brandPrimary: String?, brandSecondary: String?, content: @Composable () -> Unit) {
    val dark = when (settings.theme) {
        ThemeMode.System -> isSystemInDarkTheme()
        ThemeMode.Light -> false
        ThemeMode.Dark -> true
    }
    val primary = Contrast.parse(brandPrimary, Tokens.brandPrimary)
    val secondary = Contrast.parse(brandSecondary, Tokens.brandSecondary)
    var scheme = tokenScheme(dark, primary, secondary, settings.highContrast)
    if (settings.dynamicColor && !settings.highContrast && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        val context = LocalContext.current
        val dyn = if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
        val p = scheme.primary
        scheme = dyn.copy(
            primary = Contrast.ensure(p, dyn.background), onPrimary = scheme.onPrimary,
            secondary = Contrast.ensure(scheme.secondary, dyn.background), onSecondary = scheme.onSecondary,
            error = Contrast.ensure(scheme.error, dyn.background),
        )
    }
    val t = if (dark) Tokens.dark else Tokens.light
    val exp = ExpColors(
        success = Contrast.ensure(t.success, scheme.background, if (settings.highContrast) 7.0 else 4.5),
        warning = Contrast.ensure(t.warning, scheme.background, if (settings.highContrast) 7.0 else 4.5),
        danger = scheme.error,
        info = Contrast.ensure(t.info, scheme.background, if (settings.highContrast) 7.0 else 4.5),
        textSecondary = scheme.onSurfaceVariant,
        border = scheme.outline,
    )
    CompositionLocalProvider(LocalExpColors provides exp) {
        MaterialTheme(colorScheme = scheme, typography = typography(), content = content)
    }
}

@Suppress("unused")
private fun Color.hex() = String.format("#%06X", 0xFFFFFF and toArgb())
