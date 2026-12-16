// SPDX-License-Identifier: GPL-2.0-or-later
import 'package:flutter/material.dart';

import '../config/app_config.dart';
import 'contrast.dart';

/// Values of design/tokens.json (kept in sync by test/tokens_test.dart).
abstract final class Tokens {
  static const space2 = 2.0, space4 = 4.0, space8 = 8.0, space12 = 12.0, space16 = 16.0, space20 = 20.0;
  static const space24 = 24.0, space32 = 32.0, space40 = 40.0, space48 = 48.0, space64 = 64.0;
  static const radiusSm = 6.0, radiusMd = 10.0, radiusLg = 16.0;
  static const touchTarget = 48.0;
  static const readingColumn = 720.0;
  static const breakpointMedium = 600.0, breakpointExpanded = 1024.0;
  static const motionMicro = Duration(milliseconds: 150), motionScreen = Duration(milliseconds: 250);

  static const lightBackground = 0xFFFFFFFF, lightSurface = 0xFFF7F8FA, lightSurfaceSunken = 0xFFEEF0F4;
  static const lightBorder = 0xFFD5D9E0, lightText = 0xFF14171C, lightTextSecondary = 0xFF4A5361;
  static const lightSuccess = 0xFF16794A, lightWarning = 0xFF9A5B00, lightDanger = 0xFFC0262D;
  static const darkBackground = 0xFF0E1116, darkSurface = 0xFF161A21, darkSurfaceRaised = 0xFF1E232C;
  static const darkBorder = 0xFF323946, darkText = 0xFFEEF1F6, darkTextSecondary = 0xFFA9B2C1;
  static const darkSuccess = 0xFF5BD39A, darkWarning = 0xFFF2B84B, darkDanger = 0xFFFF8A8F;
}

/// Semantic colors that Material's ColorScheme does not carry.
@immutable
class ExpColors extends ThemeExtension<ExpColors> {
  const ExpColors({required this.success, required this.warning, required this.textSecondary});
  final Color success;
  final Color warning;
  final Color textSecondary;

  @override
  ExpColors copyWith({Color? success, Color? warning, Color? textSecondary}) => ExpColors(
        success: success ?? this.success,
        warning: warning ?? this.warning,
        textSecondary: textSecondary ?? this.textSecondary,
      );

  @override
  ExpColors lerp(ThemeExtension<ExpColors>? other, double t) {
    if (other is! ExpColors) return this;
    return ExpColors(
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
    );
  }
}

TextTheme _textTheme(Color text, String? family) {
  TextStyle s(double size, double lh, FontWeight w) =>
      TextStyle(fontSize: size, height: lh / size, fontWeight: w, color: text, fontFamily: family);
  return TextTheme(
    displaySmall: s(34, 41, FontWeight.w700),
    headlineMedium: s(28, 34, FontWeight.w700),
    headlineSmall: s(22, 28, FontWeight.w600),
    titleLarge: s(20, 25, FontWeight.w600),
    titleMedium: s(17, 22, FontWeight.w600),
    titleSmall: s(15, 20, FontWeight.w600),
    bodyLarge: s(17, 24, FontWeight.w400),
    bodyMedium: s(16, 21, FontWeight.w400),
    bodySmall: s(13, 18, FontWeight.w400),
    labelLarge: s(15, 20, FontWeight.w600),
    labelMedium: s(13, 18, FontWeight.w500),
    labelSmall: s(12, 16, FontWeight.w500),
  );
}

/// Builds the app theme from the tokens and the white-label brand colors; brand colors are adjusted until
/// they reach 4.5:1 against the background (and the high-contrast variant 7:1).
ThemeData buildTheme(AppConfig config, Brightness brightness, {bool highContrast = false}) {
  final dark = brightness == Brightness.dark;
  final bg = dark ? Tokens.darkBackground : Tokens.lightBackground;
  final minRatio = highContrast ? 7.0 : 4.5;
  final primary = ensureContrast(dark ? _lighten(config.primary.value) : config.primary.value, bg, minRatio: minRatio);
  final secondary = ensureContrast(config.secondary.value, bg, minRatio: minRatio);
  final text = highContrast ? (dark ? 0xFFFFFFFF : 0xFF000000) : (dark ? Tokens.darkText : Tokens.lightText);
  final textSecondary = ensureContrast(dark ? Tokens.darkTextSecondary : Tokens.lightTextSecondary, bg, minRatio: minRatio);

  final scheme = ColorScheme(
    brightness: brightness,
    primary: Color(primary),
    onPrimary: Color(onColor(primary)),
    secondary: Color(secondary),
    onSecondary: Color(onColor(secondary)),
    error: Color(dark ? Tokens.darkDanger : Tokens.lightDanger),
    onError: Color(onColor(dark ? Tokens.darkDanger : Tokens.lightDanger)),
    surface: Color(bg),
    onSurface: Color(text),
    onSurfaceVariant: Color(textSecondary),
    surfaceContainerLowest: Color(bg),
    surfaceContainerLow: Color(dark ? Tokens.darkSurface : Tokens.lightSurface),
    surfaceContainer: Color(dark ? Tokens.darkSurface : Tokens.lightSurface),
    surfaceContainerHigh: Color(dark ? Tokens.darkSurfaceRaised : Tokens.lightSurfaceSunken),
    surfaceContainerHighest: Color(dark ? Tokens.darkSurfaceRaised : Tokens.lightSurfaceSunken),
    outline: Color(highContrast ? text : (dark ? Tokens.darkBorder : Tokens.lightBorder)),
    outlineVariant: Color(dark ? Tokens.darkBorder : Tokens.lightBorder),
  );
  final textTheme = _textTheme(Color(text), config.fontFamily);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tokens.radiusMd));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    textTheme: textTheme,
    fontFamily: config.fontFamily,
    scaffoldBackgroundColor: scheme.surface,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tokens.radiusLg),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      margin: EdgeInsets.zero,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, Tokens.touchTarget), shape: shape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(64, Tokens.touchTarget), shape: shape),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, Tokens.touchTarget), shape: shape),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Tokens.radiusMd)),
      filled: true,
      fillColor: scheme.surfaceContainerLow,
    ),
    chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tokens.radiusSm))),
    listTileTheme: const ListTileThemeData(minVerticalPadding: Tokens.space12),
    focusColor: Color(primary).withValues(alpha: 0.24),
    extensions: [
      ExpColors(
        success: Color(dark ? Tokens.darkSuccess : Tokens.lightSuccess),
        warning: Color(dark ? Tokens.darkWarning : Tokens.lightWarning),
        textSecondary: Color(textSecondary),
      ),
    ],
  );
}

int _lighten(int c) {
  final r = (c >> 16) & 0xFF, g = (c >> 8) & 0xFF, b = c & 0xFF;
  int up(int v) => v + ((255 - v) * 0.45).round();
  return 0xFF000000 | (up(r) << 16) | (up(g) << 8) | up(b);
}
