// SPDX-License-Identifier: GPL-2.0-or-later

/// Datatypes with a native editor (spec 9). Everything else uses the generic editor.
const coreDatatypes = {
  'ezstring', 'eztext', 'ezxmltext', 'ezrichtext', 'ezinteger', 'ezfloat', 'ezboolean', 'ezdate', 'ezdatetime',
  'eztime', 'ezemail', 'ezurl', 'ezimage', 'ezbinaryfile', 'ezselection', 'ezobjectrelation',
  'ezobjectrelationlist', 'ezkeyword',
};
const extendedDatatypes = {'ezmedia', 'ezcountry', 'ezisbn'};
const fileDatatypes = {'ezimage', 'ezbinaryfile', 'ezmedia'};
const hiddenDatatypes = {'ezuser', 'ezpassword'};

bool isRichText(String dt) => dt == 'ezxmltext' || dt == 'ezrichtext';

/// Turns a value of the core contract (REST JSON) into the editor's text form, which for most datatypes is
/// already the string format GraphQL `FieldInput.value` takes (spec 9).
String? encodeForEditor(String datatype, Object? v) {
  if (v == null) return null;
  switch (datatype) {
    case 'ezboolean':
      if (v is bool) return v ? '1' : '0';
      return '$v' == '1' || '$v' == 'true' ? '1' : '0';
    case 'ezinteger':
    case 'ezfloat':
      return '$v';
    case 'ezdate':
    case 'ezdatetime':
      if (v is num) return '${v.toInt()}';
      final d = DateTime.tryParse('$v');
      return d == null ? null : '${d.millisecondsSinceEpoch ~/ 1000}';
    case 'eztime':
      if (v is num) {
        final s = v.toInt();
        return '${(s ~/ 3600).toString().padLeft(2, '0')}:${((s % 3600) ~/ 60).toString().padLeft(2, '0')}';
      }
      final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch('$v');
      return m == null ? null : '${m[1]!.padLeft(2, '0')}:${m[2]}';
    case 'ezurl':
      if (v is Map) {
        final url = v['url'] ?? '';
        final text = v['text'] ?? v['label'];
        return text == null || '$text'.isEmpty ? '$url' : '$url|$text';
      }
      return '$v';
    case 'ezxmltext':
    case 'ezrichtext':
      if (v is Map) {
        final html = v['html'];
        if (html is String) return htmlToLite(html);
        return (v['text'] as String?) ?? '';
      }
      return '$v';
    case 'ezobjectrelation':
      if (v is Map && v['id'] != null) return '${v['id']}';
      return v is num ? '${v.toInt()}' : null;
    case 'ezobjectrelationlist':
      if (v is List) return v.map((e) => e is Map ? e['id'] : e).where((e) => e != null).join('-');
      return '$v';
    case 'ezkeyword':
      if (v is List) return v.join(', ');
      return '$v';
    case 'ezselection':
      // written as the option names, '|' separated (kernel datatypes.md, "Writing fields")
      if (v is List) return v.map((e) => e is Map ? (e['name'] ?? e['identifier'] ?? e['value']) : e).join('|');
      if (v is Map) return '${v['name'] ?? v['identifier'] ?? v['value']}';
      return '$v';
    case 'ezcountry':
      if (v is List) return v.map((e) => e is Map ? (e['alpha2'] ?? e['code']) : e).join(',');
      if (v is Map) return '${v['alpha2'] ?? v['code']}';
      return '$v';
    case 'ezimage':
    case 'ezbinaryfile':
    case 'ezmedia':
      return null; // files are uploaded, never sent as a value
  }
  if (v is String) return v;
  if (v is num || v is bool) return '$v';
  return null;
}

/// The `format` of FieldInput for a datatype: rich text is sent as HTML, everything else RAW (null).
String? formatFor(String datatype) => isRichText(datatype) ? 'HTML' : null;

/// The value to send: rich text from the editor's light markup to the simple HTML the kernel converts.
String? valueForSend(String datatype, String? editorValue) {
  if (editorValue == null) return null;
  if (isRichText(datatype)) return liteToHtml(editorValue);
  return editorValue;
}

// ------------------------------------------------------------------ light markup <-> simple HTML
//
// The rich text editor keeps a small, readable markup the toolbar writes (paragraphs separated by blank lines,
// ## headings, - and 1. lists, > quotes, **bold**, *italic*, [text](url)), and sends simple HTML
// (FieldInput format HTML: p, h2-h4, strong, em, a, ul, ol, li, blockquote), which the kernel's input parser reads.

String _esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

String _inline(String s) {
  var out = _esc(s);
  out = out.replaceAllMapped(RegExp(r'\[([^\]]+)\]\((https?://[^)\s]+|/[^)\s]*)\)'), (m) => '<a href="${m[2]}">${m[1]}</a>');
  out = out.replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => '<strong>${m[1]}</strong>');
  out = out.replaceAllMapped(RegExp(r'(?<![*\w])\*(?!\s)(.+?)(?<!\s)\*(?![*\w])'), (m) => '<em>${m[1]}</em>');
  return out;
}

String liteToHtml(String lite) {
  final blocks = lite.replaceAll('\r\n', '\n').split(RegExp(r'\n\s*\n'));
  final out = StringBuffer();
  for (final raw in blocks) {
    final b = raw.trimRight();
    if (b.trim().isEmpty) continue;
    final lines = b.split('\n');
    final h = RegExp(r'^(#{2,4})\s+(.*)$').firstMatch(b.trim());
    if (lines.length == 1 && h != null) {
      final level = h[1]!.length;
      out.write('<h$level>${_inline(h[2]!.trim())}</h$level>');
    } else if (lines.every((l) => RegExp(r'^\s*[-*]\s+').hasMatch(l))) {
      out.write('<ul>');
      for (final l in lines) {
        out.write('<li>${_inline(l.replaceFirst(RegExp(r'^\s*[-*]\s+'), ''))}</li>');
      }
      out.write('</ul>');
    } else if (lines.every((l) => RegExp(r'^\s*\d+[.)]\s+').hasMatch(l))) {
      out.write('<ol>');
      for (final l in lines) {
        out.write('<li>${_inline(l.replaceFirst(RegExp(r'^\s*\d+[.)]\s+'), ''))}</li>');
      }
      out.write('</ol>');
    } else if (lines.every((l) => l.trimLeft().startsWith('>'))) {
      final text = lines.map((l) => l.trimLeft().substring(1).trim()).join(' ');
      out.write('<blockquote><p>${_inline(text)}</p></blockquote>');
    } else {
      out.write('<p>${lines.map((l) => _inline(l.trim())).join('<br>')}</p>');
    }
  }
  return out.toString();
}

String _unesc(String s) => s
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&');

String _inlineBack(String html) {
  var s = html;
  s = s.replaceAllMapped(RegExp(r'<a\b[^>]*href="([^"]*)"[^>]*>(.*?)</a>', dotAll: true), (m) => '[${_strip(m[2]!)}](${m[1]})');
  s = s.replaceAllMapped(RegExp(r'<(strong|b)\b[^>]*>(.*?)</\1>', dotAll: true), (m) => '**${m[2]}**');
  s = s.replaceAllMapped(RegExp(r'<(em|i)\b[^>]*>(.*?)</\1>', dotAll: true), (m) => '*${m[2]}*');
  s = s.replaceAll(RegExp(r'<br\s*/?>'), '\n');
  return _unesc(_strip(s)).trim();
}

String _strip(String s) => s.replaceAll(RegExp(r'<[^>]+>'), '');

/// Best-effort conversion of the kernel's rendered HTML back to the light markup.
String htmlToLite(String html) {
  final out = <String>[];
  final re = RegExp(r'<(h[1-6]|p|ul|ol|blockquote|pre|table)\b[^>]*>(.*?)</\1>', dotAll: true, caseSensitive: false);
  var matched = false;
  for (final m in re.allMatches(html)) {
    matched = true;
    final tag = m[1]!.toLowerCase();
    final body = m[2]!;
    switch (tag) {
      case 'h1':
      case 'h2':
        out.add('## ${_inlineBack(body)}');
      case 'h3':
        out.add('### ${_inlineBack(body)}');
      case 'h4':
      case 'h5':
      case 'h6':
        out.add('#### ${_inlineBack(body)}');
      case 'ul':
      case 'ol':
        final items = RegExp(r'<li\b[^>]*>(.*?)</li>', dotAll: true).allMatches(body).toList();
        out.add([
          for (var i = 0; i < items.length; i++) '${tag == 'ul' ? '-' : '${i + 1}.'} ${_inlineBack(items[i][1]!)}',
        ].join('\n'));
      case 'blockquote':
        out.add('> ${_inlineBack(body)}');
      default:
        final t = _inlineBack(body);
        if (t.isNotEmpty) out.add(t);
    }
  }
  if (!matched) return _inlineBack(html);
  return out.join('\n\n');
}
