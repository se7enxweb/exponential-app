// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:math' as math;

/// WCAG 2.x relative luminance of an ARGB color.
double relativeLuminance(int argb) {
  double ch(int v) {
    final c = v / 255.0;
    return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = ch((argb >> 16) & 0xFF);
  final g = ch((argb >> 8) & 0xFF);
  final b = ch(argb & 0xFF);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/// WCAG contrast ratio between two colors (1..21).
double contrastRatio(int a, int b) {
  final la = relativeLuminance(a);
  final lb = relativeLuminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/// Darkens (on a light background) or lightens (on a dark one) [fg] in small steps until it reaches
/// [minRatio] against [bg] (spec section 11: the same rule on every platform). Returns [fg] unchanged when it
/// already passes.
int ensureContrast(int fg, int bg, {double minRatio = 4.5}) {
  if (contrastRatio(fg, bg) >= minRatio) return fg;
  final darken = relativeLuminance(bg) > 0.5;
  var r = (fg >> 16) & 0xFF, g = (fg >> 8) & 0xFF, b = fg & 0xFF;
  for (var i = 0; i < 100; i++) {
    if (darken) {
      r = (r * 0.95).floor();
      g = (g * 0.95).floor();
      b = (b * 0.95).floor();
    } else {
      r = r + ((255 - r) * 0.08).ceil();
      g = g + ((255 - g) * 0.08).ceil();
      b = b + ((255 - b) * 0.08).ceil();
    }
    final c = 0xFF000000 | (r.clamp(0, 255) << 16) | (g.clamp(0, 255) << 8) | b.clamp(0, 255);
    if (contrastRatio(c, bg) >= minRatio) return c;
  }
  return darken ? 0xFF000000 : 0xFFFFFFFF;
}

/// Black or white, whichever reads better on [bg].
int onColor(int bg) => contrastRatio(0xFFFFFFFF, bg) >= contrastRatio(0xFF000000, bg) ? 0xFFFFFFFF : 0xFF000000;
