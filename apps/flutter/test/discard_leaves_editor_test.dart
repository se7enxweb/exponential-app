// SPDX-License-Identifier: GPL-2.0-or-later
// Discarding a draft leaves the editor (owner report 2026-12-17: "Discard draft" kept the app in the editor).
import 'package:exponential_app/features/editor/edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

GoRouter _router(String initial) => GoRouter(initialLocation: initial, routes: [
      GoRoute(path: '/', builder: (_, __) => const Text('home')),
      GoRoute(path: '/edit/drafts', builder: (_, __) => const Text('my drafts')),
      GoRoute(
        path: '/edit/:id/:version',
        builder: (context, __) => TextButton(onPressed: () => leaveEditorAfterDiscard(context), child: const Text('discard')),
      ),
    ]);

void main() {
  testWidgets('opened from a page: back to that page', (tester) async {
    final router = _router('/');
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.push('/edit/5/4');
    await tester.pumpAndSettle();
    await tester.tap(find.text('discard'));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(find.text('discard'), findsNothing);
  });

  testWidgets('opened directly (a link, a reload): to My drafts, never stuck in the editor', (tester) async {
    final router = _router('/edit/5/4');
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('discard'));
    await tester.pumpAndSettle();
    expect(find.text('my drafts'), findsOneWidget);
    expect(find.text('discard'), findsNothing);
  });
}
