// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:exponential_app/design/theme.dart';
import 'package:flutter_test/flutter_test.dart';

int _hex(String s) => 0xFF000000 | int.parse(s.substring(1), radix: 16);

void main() {
  final tokens = jsonDecode(File('../../design/tokens.json').readAsStringSync()) as Map<String, dynamic>;
  Map<String, dynamic> g(String path) =>
      path.split('.').fold<dynamic>(tokens, (m, k) => (m as Map)[k]) as Map<String, dynamic>;

  test('Tokens mirror design/tokens.json', () {
    final light = g('color.light');
    final dark = g('color.dark');
    expect(Tokens.lightText, _hex(light['textPrimary']['\$value'] as String));
    expect(Tokens.lightTextSecondary, _hex(light['textSecondary']['\$value'] as String));
    expect(Tokens.lightDanger, _hex(light['danger']['\$value'] as String));
    expect(Tokens.darkBackground, _hex(dark['background']['\$value'] as String));
    expect(Tokens.darkText, _hex(dark['textPrimary']['\$value'] as String));
    final space = g('space');
    expect(Tokens.space16, (space['lg'] as num).toDouble());
    expect(Tokens.space24, (space['2xl'] as num).toDouble());
    final radius = g('radius');
    expect(Tokens.radiusMd, (radius['md'] as num).toDouble());
    expect(Tokens.readingColumn, (g('size')['readingColumnMax'] as num).toDouble());
  });

  test('the l10n catalogs have the same keys', () {
    Map<String, dynamic> arb(String l) => jsonDecode(File('lib/l10n/app_$l.arb').readAsStringSync()) as Map<String, dynamic>;
    final en = arb('en').keys.where((k) => !k.startsWith('@')).toSet();
    final de = arb('de').keys.where((k) => !k.startsWith('@')).toSet();
    expect(de, en);
  });
}
