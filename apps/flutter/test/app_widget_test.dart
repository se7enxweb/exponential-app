// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:io';

import 'package:exponential_app/config/app_config.dart';
import 'package:exponential_app/core/app_state.dart';
import 'package:exponential_app/core/auth/session.dart';
import 'package:exponential_app/core/sites/local_data.dart';
import 'package:exponential_app/core/storage/cache_store_memory.dart';
import 'package:exponential_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _fx(String name) => File('../../contract/fixtures/$name').readAsStringSync();

/// Answers the core contract from the recorded fixtures; everything else is "switched off".
http.Client fixtureClient() => MockClient((r) async {
      final p = r.url.path;
      const json = {'content-type': 'application/json; charset=utf-8'};
      if (p.endsWith('/version')) return http.Response(_fx('version.json'), 200, headers: json);
      if (p.endsWith('/resolve')) return http.Response(_fx('resolve-root.json'), 200, headers: json);
      if (p.endsWith('/locations/97/children')) return http.Response(_fx('children-97.json'), 200, headers: json);
      if (p.endsWith('/locations/170')) return http.Response(_fx('location-170.json'), 200, headers: json);
      if (p.endsWith('/children')) return http.Response('{"items":[],"links":{"self":""}}', 200, headers: json);
      if (p.endsWith('/api/graphql')) {
        return http.Response(
            '{"data":{"currentUser":{"id":10,"login":"anonymous","name":"Anonymous","anonymous":true,"signedInBy":"anonymous"},'
            '"siteaccess":{"name":"site","languages":["eng-US"],"rootNodeId":2,"schemaHash":"x"},"translations":[]}}',
            200,
            headers: json);
      }
      return http.Response('{"code":"not_found"}', 404, headers: json);
    });

Future<AppState> makeState({ThemeMode theme = ThemeMode.light}) async {
  SharedPreferences.setMockInitialValues({'settings.theme': theme.name});
  final local = await LocalData.open();
  final config = AppConfig.fromJson({
    'sites': {
      'default': 'demo',
      'list': [
        {'id': 'demo', 'name': 'Exponential Demo', 'baseUrl': 'https://demo.exponential.earth'},
      ],
    },
  });
  final s = AppState(
    config: config,
    local: local,
    secrets: MemorySecretStore(),
    httpClient: fixtureClient(),
    storeFactory: (_) => MemoryCacheStore(),
  );
  await s.init();
  return s;
}

Future<void> pumpApp(WidgetTester tester, AppState s, {Locale? locale, double textScale = 1, Size size = const Size(400, 860)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (locale != null) await s.setLocale(locale);
  await s.setTextScale(textScale);
  await tester.pumpWidget(ExponentialApp(state: s));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('Home shows the root and its children (EN)', (tester) async {
    final s = await makeState();
    await pumpApp(tester, s);
    expect(find.text('Fit & Healthy'), findsWidgets);
    expect(find.text('Fitness'), findsWidgets);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
  });

  testWidgets('German navigation labels', (tester) async {
    final s = await makeState();
    await pumpApp(tester, s, locale: const Locale('de'));
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Suche'), findsOneWidget);
  });

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('No overflow at 200 % text on a phone ($theme)', (tester) async {
      final s = await makeState(theme: theme);
      await pumpApp(tester, s, textScale: 2.0);
      expect(tester.takeException(), isNull);
      expect(find.text('Fit & Healthy'), findsWidgets);
    });
  }

  testWidgets('Expanded layout uses the navigation rail', (tester) async {
    final s = await makeState();
    await pumpApp(tester, s, size: const Size(1280, 900));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Content of a recipe renders rich text and the actions', (tester) async {
    final s = await makeState();
    await pumpApp(tester, s);
    final router = tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!;
    (router as dynamic).push('/location/170');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Power-up Smoothie'), findsWidgets);
    expect(find.byTooltip('Bookmark'), findsOneWidget);
    expect(find.byTooltip('Share'), findsOneWidget);
  });

  testWidgets('The title of a content page is on the app bar, not over the main photo', (tester) async {
    final s = await makeState();
    await pumpApp(tester, s, size: const Size(1440, 900));
    final router = tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!;
    (router as dynamic).push('/location/170');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final hero = find.byKey(const ValueKey('content-hero'));
    expect(hero, findsOneWidget);
    final bar = find.byType(SliverAppBar);
    expect(tester.widget<SliverAppBar>(bar).flexibleSpace, isNull);
    final barTitle = find.descendant(of: bar, matching: find.text('Power-up Smoothie'));
    expect(barTitle, findsOneWidget);
    expect(tester.getRect(barTitle).overlaps(tester.getRect(hero)), isFalse);
    final appBar = find.descendant(of: bar, matching: find.byType(AppBar));
    expect(tester.getRect(hero).top, greaterThanOrEqualTo(tester.getRect(appBar).bottom));
  });

  testWidgets('Reader-only: no mode switcher for anonymous users', (tester) async {
    final s = await makeState();
    await pumpApp(tester, s);
    expect(s.availableModes, [AppMode.reader]);
    expect(find.byType(SegmentedButton<AppMode>), findsNothing);
  });

  testWidgets('Semantics: navigation destinations have labels', (tester) async {
    final handle = tester.ensureSemantics();
    final s = await makeState();
    await pumpApp(tester, s);
    expect(find.bySemanticsLabel(RegExp('Home')), findsWidgets);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
