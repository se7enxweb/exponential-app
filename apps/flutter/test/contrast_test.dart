// SPDX-License-Identifier: GPL-2.0-or-later
import 'package:exponential_app/config/app_config.dart';
import 'package:exponential_app/design/contrast.dart';
import 'package:exponential_app/design/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

int _argb(Color c) => c.toARGB32();

void main() {
  test('contrast ratio of black on white is 21', () {
    expect(contrastRatio(0xFF000000, 0xFFFFFFFF), closeTo(21, 0.01));
  });

  test('a brand color that fails is adjusted to 4.5:1', () {
    const orange = 0xFFF15A28;
    expect(contrastRatio(orange, 0xFFFFFFFF), lessThan(4.5));
    final fixed = ensureContrast(orange, 0xFFFFFFFF);
    expect(contrastRatio(fixed, 0xFFFFFFFF), greaterThanOrEqualTo(4.5));
  });

  for (final b in Brightness.values) {
    for (final hc in [false, true]) {
      test('theme pairs reach their ratio ($b, high contrast $hc)', () {
        final t = buildTheme(const AppConfig(), b, highContrast: hc);
        final s = t.colorScheme;
        final min = hc ? 7.0 : 4.5;
        expect(contrastRatio(_argb(s.primary), _argb(s.surface)), greaterThanOrEqualTo(min));
        expect(contrastRatio(_argb(s.onSurface), _argb(s.surface)), greaterThanOrEqualTo(min));
        expect(contrastRatio(_argb(s.onSurfaceVariant), _argb(s.surface)), greaterThanOrEqualTo(min));
        expect(contrastRatio(_argb(s.onPrimary), _argb(s.primary)), greaterThanOrEqualTo(4.5));
      });
    }
  }
}
