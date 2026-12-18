// SPDX-License-Identifier: GPL-2.0-or-later
//
// End-to-end proof on a real site (CI workflow e2e-demo.yml, every platform build: Linux, web, Android): signed in
// with the OAuth token the workflow obtained through the site's own sign-in and consent pages, the app opens the
// "Test drafts" folder in the editor, changes its name, saves a draft, discards it, and checks on the site that no
// draft is left and the published name is unchanged. The edit never leaves the test folder.
//
//   flutter test integration_test/demo_edit_test.dart -d <device> \
//     --dart-define=E2E_SITE=https://demo.exponential.earth --dart-define=E2E_ACCESS_TOKEN=... --dart-define=E2E_NODE=...
import 'package:exponential_app/config/app_config.dart';
import 'package:exponential_app/config/build_info.dart';
import 'package:exponential_app/core/api/site_api.dart';
import 'package:exponential_app/core/app_state.dart';
import 'package:exponential_app/core/auth/session.dart';
import 'package:exponential_app/core/sites/local_data.dart';
import 'package:exponential_app/core/storage/cache_store_memory.dart';
import 'package:exponential_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const site = String.fromEnvironment('E2E_SITE', defaultValue: 'https://demo.exponential.earth');
const token = String.fromEnvironment('E2E_ACCESS_TOKEN');
const nodeId = int.fromEnvironment('E2E_NODE');

/// Every snackbar text the app showed, for the log when a step fails.
final seen = <String>{};

Future<void> settle(WidgetTester tester, {int seconds = 20, Finder? until}) async {
  for (var i = 0; i < seconds * 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
    for (final e in find.descendant(of: find.byType(SnackBar), matching: find.byType(Text)).evaluate()) {
      final t = (e.widget as Text).data;
      if (t != null) seen.add(t);
    }
    if (until != null && until.evaluate().isNotEmpty) return;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('signed in: open Test drafts, save a draft, discard it', (tester) async {
    expect(token, isNotEmpty, reason: 'E2E_ACCESS_TOKEN is not set');
    expect(nodeId, greaterThan(0), reason: 'E2E_NODE is not set');

    SharedPreferences.setMockInitialValues({});
    final local = await LocalData.open();
    final config = AppConfig.fromJson({
      'sites': {
        'default': 'demo',
        'list': [
          {'id': 'demo', 'name': 'Exponential Demo', 'baseUrl': site},
        ],
      },
    });
    final state = AppState(config: config, local: local, secrets: MemorySecretStore(), storeFactory: (_) => MemoryCacheStore())
      ..buildInfo = BuildInfo.unknown;
    await state.init();
    await state.auth.save(Session(siteId: 'demo', accessToken: token, expiresAt: DateTime.now().add(const Duration(minutes: 50))));
    await state.refreshCapabilities();

    // signed in as the end-to-end editor, with the editorial operations of the site
    expect(state.caps.session?.anonymous, isFalse, reason: 'the token does not sign in');
    expect(state.caps.canEdit, isTrue);
    expect(state.caps.editorial, isNotNull, reason: 'the site offers no editorial operations');

    final folder = (await SiteApi.guard(() => state.api.location(nodeId))).value;
    final publishedName = folder.name;
    final contentId = folder.id;
    Future<bool> hasDraft() async =>
        (await state.editor.myDrafts()).any((d) => (d['objectId'] as num?)?.toInt() == contentId);
    expect(await hasDraft(), isFalse, reason: 'a draft of the test folder is left from an earlier run');

    await tester.pumpWidget(ExponentialApp(state: state));
    await settle(tester, seconds: 5);
    final router = tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!;
    (router as dynamic).push('/edit/$contentId/0');
    await settle(tester, until: find.widgetWithText(OutlinedButton, 'Save draft'));
    expect(find.widgetWithText(OutlinedButton, 'Save draft'), findsOneWidget);

    // the folder's name field: the text field that shows the published name
    await settle(tester, seconds: 20,
        until: find.byWidgetPredicate((w) => w is TextField && w.controller?.text == publishedName));
    final nameField = find.byWidgetPredicate((w) => w is TextField && w.controller?.text == publishedName);
    expect(nameField, findsOneWidget, reason: 'the name field of the folder is not in the form');
    await tester.enterText(nameField, '$publishedName (e2e ${DateTime.now().toUtc().toIso8601String()})');
    await tester.pump();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Save draft'));
    await settle(tester, seconds: 40, until: find.text('Draft saved'));
    final saved = await hasDraft();
    // the reason carries what the app showed: the web driver does not pass the browser console to the log
    final why = saved
        ? ''
        : 'messages: ${seen.join(' | ')}; local drafts: '
            '${state.drafts.map((d) => '${d.key} pending=${d.pendingSave}').join(', ')}; '
            'my drafts on the site: ${await state.editor.myDrafts()}';
    expect(saved, isTrue, reason: 'the draft was not saved on the site. $why');

    // discard from the editor's menu, confirmed
    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await settle(tester, seconds: 2);
    await tester.tap(find.text('Discard draft').last);
    await settle(tester, seconds: 2);
    await tester.tap(find.widgetWithText(FilledButton, 'Discard draft'));
    await settle(tester, seconds: 15);

    expect(await hasDraft(), isFalse, reason: 'the draft is still on the site after Discard');
    final after = (await SiteApi.guard(() => state.api.location(nodeId))).value;
    expect(after.name, publishedName, reason: 'the published folder changed');
  });
}
