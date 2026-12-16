// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:exponential_app/config/app_config.dart';
import 'package:exponential_app/config/build_info.dart';
import 'package:exponential_app/core/app_state.dart';
import 'package:exponential_app/features/settings/about_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_widget_test.dart' show makeState, pumpApp;

void main() {
  test('the build-info file is generated and complete', () {
    final j = jsonDecode(File('assets/build/build_info.json').readAsStringSync()) as Map<String, dynamic>;
    final b = BuildInfo.fromJson(j);
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: ${b.version}'));
    expect(b.line, b.version.split('.').take(2).join('.'));
    expect(b.released, isNotEmpty);
    expect(j.keys, containsAll(['version', 'line', 'branch', 'commit', 'tag', 'released', 'buildDate', 'contributors']));
  });

  test('the bundled license is the repository license', () {
    expect(File('assets/legal/LICENSE.txt').readAsStringSync(), File('../../LICENSE').readAsStringSync());
  });

  testWidgets('doc.exponential.earth is in Settings and in the help menu (spec S2: three places)', (tester) async {
    final AppState s = await makeState();
    await pumpApp(tester, s, size: const Size(800, 2400));
    final router = tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!;
    (router as dynamic).go('/settings');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.scrollUntilVisible(find.byKey(const ValueKey('settings-help-docs')), 300);
    expect(find.text('Help & documentation'), findsOneWidget);
    expect(find.text('https://doc.exponential.earth'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-help-menu')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Exponential Documentation'), findsOneWidget);
  });

  test('the documentation and demo addresses default to doc.exponential.earth and the Pages site', () {
    const c = AppConfig();
    expect(c.docsUrl, 'https://doc.exponential.earth');
    expect(c.flutterWebUrl, 'https://se7enxweb.github.io/exponential-app/');
    expect(c.webAppUrl, 'https://se7enxweb.github.io/exponential-app/web/');
    expect(c.webAppAboutUrl, 'https://se7enxweb.github.io/exponential-app/web/about');
    expect(c.headlessGuideUrl, 'https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md');
    expect(c.oauthGuideUrl, 'https://doc.exponential.earth/exphelp/viewer/headless/authentication.md');
  });

  test('copyright line matches the kernel style', () {
    expect(copyrightLine(1998, 2026, 'Exponential Foundation and 7x'),
        'Copyright (C) 1998 - 2026 Exponential Foundation and 7x and contributors');
    expect(copyrightLine(2026, 2026, 'Acme'), 'Copyright (C) 2026 Acme and contributors');
  });

  test('support links and copyright holder come from the configuration, with defaults', () {
    final d = AppConfig.fromJson(const {});
    expect(d.forumUrl, 'https://share.exponential.earth');
    expect(d.docsUrl, 'https://doc.exponential.earth');
    expect(d.copyrightHolder, 'Exponential Foundation and 7x');
    final c = AppConfig.fromJson({
      'app': {'copyrightHolder': 'Acme Media', 'copyrightStartYear': 2020},
      'support': {'forumUrl': 'https://help.acme.example', 'commercialUrl': null},
    });
    expect(c.copyrightHolder, 'Acme Media');
    expect(c.copyrightStartYear, 2020);
    expect(c.forumUrl, 'https://help.acme.example');
    expect(c.commercialUrl, isNull);
    expect(c.warnings, isEmpty);
  });

  for (final dark in [false, true]) {
    for (final locale in const [Locale('en'), Locale('de')]) {
      testWidgets('About screen ($locale, dark $dark)', (tester) async {
        final AppState s = await makeState(theme: dark ? ThemeMode.dark : ThemeMode.light);
        s.buildInfo = const BuildInfo(
          version: '0.1.0',
          line: '0.1',
          branch: 'main',
          commit: 'abc1234',
          tag: 'v0.1.0',
          released: '2026-12-16',
          contributors: ['7x'],
        );
        await pumpApp(tester, s, locale: locale, size: const Size(800, 1400));
        final router = tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!;
        (router as dynamic).push('/about');
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(AboutScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('0.1 · main · abc1234'), findsOneWidget);
        expect(find.textContaining('v0.1.0'), findsOneWidget);
        expect(find.textContaining('Copyright (C) 1998 - 2026 Exponential Foundation and 7x and contributors'), findsOneWidget);
        expect(find.textContaining('GPL-2.0-or-later'), findsWidgets);
        expect(find.text(locale.languageCode == 'de' ? 'Über' : 'About'), findsWidgets);
        // spec S2, required test: doc.exponential.earth and both Pages addresses
        expect(find.text('https://doc.exponential.earth'), findsWidgets);
        expect(find.text('https://se7enxweb.github.io/exponential-app/'), findsOneWidget);
        expect(find.text('https://se7enxweb.github.io/exponential-app/web/'), findsOneWidget);
        expect(find.text(locale.languageCode == 'de' ? 'Dokumentation' : 'Documentation'), findsWidgets);
        expect(find.text(locale.languageCode == 'de' ? 'Online ausprobieren' : 'Try it online'), findsOneWidget);
        // the documentation comes first: under the version block, above the copyright
        final docs = tester.getTopLeft(find.byKey(const ValueKey('about-docs-main'))).dy;
        final version = tester.getTopLeft(find.textContaining('0.1 · main · abc1234')).dy;
        final copyright = tester.getTopLeft(find.textContaining('Copyright (C) 1998')).dy;
        expect(docs, greaterThan(version));
        expect(docs, lessThan(copyright));
      });
    }
  }
}
