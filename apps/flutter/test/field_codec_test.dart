// SPDX-License-Identifier: GPL-2.0-or-later
import 'package:exponential_app/features/editor/field_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('encodeForEditor, one per Core datatype (spec 9)', () {
    test('text types', () {
      expect(encodeForEditor('ezstring', 'Title'), 'Title');
      expect(encodeForEditor('eztext', 'a\nb'), 'a\nb');
      expect(encodeForEditor('ezemail', 'a@b.c'), 'a@b.c');
    });
    test('numbers and booleans', () {
      expect(encodeForEditor('ezinteger', 42), '42');
      expect(encodeForEditor('ezfloat', 3.5), '3.5');
      expect(encodeForEditor('ezboolean', true), '1');
      expect(encodeForEditor('ezboolean', false), '0');
    });
    test('dates become Unix timestamps', () {
      expect(encodeForEditor('ezdate', '2026-01-01T00:00:00Z'), '1767225600');
      expect(encodeForEditor('ezdatetime', 1767225600), '1767225600');
    });
    test('url, relations, keywords, selection', () {
      expect(encodeForEditor('ezurl', {'url': 'https://x.org', 'text': 'X'}), 'https://x.org|X');
      expect(encodeForEditor('ezurl', {'url': 'https://x.org'}), 'https://x.org');
      expect(encodeForEditor('ezobjectrelation', {'id': 57, 'name': 'A'}), '57');
      expect(encodeForEditor('ezobjectrelationlist', [{'id': 57}, {'id': 58}]), '57-58');
      expect(encodeForEditor('ezkeyword', ['a', 'b']), 'a, b');
      expect(encodeForEditor('ezselection', [{'id': 1, 'name': 'Red'}, {'id': 3, 'name': 'Blue'}]), 'Red|Blue');
      expect(encodeForEditor('eztime', '13:45:00'), '13:45');
      expect(encodeForEditor('eztime', 49500), '13:45');
    });
    test('files are never values', () {
      expect(encodeForEditor('ezimage', {'url': 'x'}), isNull);
      expect(encodeForEditor('ezbinaryfile', {'url': 'x'}), isNull);
    });
    test('rich text goes through the light markup', () {
      expect(encodeForEditor('ezxmltext', {'html': '<p>Hi <strong>you</strong></p>'}), 'Hi **you**');
      expect(formatFor('ezxmltext'), 'HTML');
      expect(formatFor('ezstring'), isNull);
    });
  });

  group('light markup', () {
    test('to HTML', () {
      expect(liteToHtml('Hello **bold** and *it*'), '<p>Hello <strong>bold</strong> and <em>it</em></p>');
      expect(liteToHtml('## Steps'), '<h2>Steps</h2>');
      expect(liteToHtml('- a\n- b'), '<ul><li>a</li><li>b</li></ul>');
      expect(liteToHtml('1. a\n2. b'), '<ol><li>a</li><li>b</li></ol>');
      expect(liteToHtml('> wise'), '<blockquote><p>wise</p></blockquote>');
      expect(liteToHtml('[Site](https://x.org)'), '<p><a href="https://x.org">Site</a></p>');
      expect(liteToHtml('a < b & c'), '<p>a &lt; b &amp; c</p>');
      expect(liteToHtml('one\n\ntwo'), '<p>one</p><p>two</p>');
    });
    test('round trip', () {
      const lite = '## Title\n\nSome **bold** text with a [link](https://x.org).\n\n- one\n- two\n\n1. first\n2. second\n\n> quote';
      expect(htmlToLite(liteToHtml(lite)), lite);
    });
  });
}
