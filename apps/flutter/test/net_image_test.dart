// SPDX-License-Identifier: GPL-2.0-or-later
import 'package:exponential_app/core/api/image_url.dart';
import 'package:exponential_app/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _base = 'https://demo.exponential.earth';
const _jpg = '$_base/var/site/storage/images/fit-healthy/fitness/a/783-1-eng-US/a_large.jpg';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 320, height: 180, child: child))));

void main() {
  group('resolveImageUrl', () {
    test('keeps an absolute https address', () {
      expect(resolveImageUrl(_jpg, base: _base), _jpg);
    });
    test('resolves a site-relative source of rich text against the site', () {
      expect(resolveImageUrl('/var/site/storage/images/media/images/running/2653-1-eng-US/running_i1320.jpg', base: _base),
          '$_base/var/site/storage/images/media/images/running/2653-1-eng-US/running_i1320.jpg');
      expect(resolveImageUrl('var/x.png', base: '$_base/'), '$_base/var/x.png');
    });
    test('gives a protocol-relative source the scheme of the site', () {
      expect(resolveImageUrl('//cdn.example.org/a.png', base: _base), 'https://cdn.example.org/a.png');
    });
    test('upgrades http to https under an https site', () {
      expect(resolveImageUrl('http://demo.exponential.earth/a.png', base: _base), '$_base/a.png');
      expect(resolveImageUrl('http://intranet.local/a.png', base: 'http://intranet.local'), 'http://intranet.local/a.png');
    });
    test('has nothing for an empty source and keeps data addresses', () {
      expect(resolveImageUrl(null, base: _base), isNull);
      expect(resolveImageUrl('  ', base: _base), isNull);
      expect(resolveImageUrl('data:image/png;base64,AAAA', base: _base), 'data:image/png;base64,AAAA');
    });
  });

  testWidgets('NetImage shows site images through an HTML element on the web (no CORS needed)', (tester) async {
    await tester.pumpWidget(_host(const NetImage(_jpg, alt: 'Runner on a track')));
    final img = tester.widget<Image>(find.byType(Image));
    expect(NetImage.webStrategy, WebHtmlElementStrategy.prefer);
    expect(img.webHtmlElementStrategy, WebHtmlElementStrategy.prefer);
    expect((img.image as NetworkImage).url, _jpg);
    expect(img.semanticLabel, 'Runner on a track');
    expect(img.errorBuilder, isNotNull);
  });

  testWidgets('NetImage without a source shows the neutral placeholder, not blank space', (tester) async {
    await tester.pumpWidget(_host(const NetImage(null)));
    expect(find.byType(Image), findsNothing);
    expect(find.byKey(const ValueKey('net-image-placeholder')), findsOneWidget);
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
  });

  testWidgets('a failed image shows a visible placeholder with its alt text', (tester) async {
    await tester.pumpWidget(_host(const NetImage(_jpg, alt: 'Runner on a track')));
    final img = tester.widget<Image>(find.byType(Image));
    await tester.pumpWidget(_host(Builder(builder: (c) => img.errorBuilder!(c, Exception('blocked'), null))));
    expect(find.byKey(const ValueKey('net-image-failed')), findsOneWidget);
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    expect(find.text('Runner on a track'), findsOneWidget);
  });
}
