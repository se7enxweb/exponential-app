// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:exponential_app/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the shipped configuration parses without warnings', () {
    final j = jsonDecode(File('assets/config/app.config.json').readAsStringSync()) as Map<String, dynamic>;
    final c = AppConfig.fromJson(j);
    expect(c.warnings, isEmpty);
    expect(c.name, 'Exponential');
    expect(c.sites.single.baseUrl, 'https://demo.exponential.earth');
    expect(c.primary.value, 0xFFF15A28);
    expect(c.locales, containsAll(['en', 'de']));
  });

  test('the bundled copy equals config/app.config.json of the repository', () {
    expect(File('assets/config/app.config.json').readAsStringSync(), File('../../config/app.config.json').readAsStringSync());
  });

  test('defaults, unknown keys and bad colors', () {
    final c = AppConfig.fromJson({
      'app': {'name': 'Acme News'},
      'brand': {'primary': 'blue'},
      'modes': {'admin': false},
      'surprise': 1,
      'sites': {
        'list': [
          {'id': 'a', 'name': 'A', 'baseUrl': 'https://a.example'},
          {'id': 'b', 'baseUrl': 'ftp://b.example'},
        ],
      },
    });
    expect(c.name, 'Acme News');
    expect(c.shortName, 'Acme News');
    expect(c.primary, const AppConfig().primary);
    expect(c.adminMode, isFalse);
    expect(c.editorMode, isTrue);
    expect(c.warnings.length, 3);
    expect(c.sites.map((s) => s.id), ['a']);
  });
}
