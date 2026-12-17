#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""The Locale Kit strings of the Haiku app and its German catalog.

    python3 apps/haiku/tool/catalog_strings.py --check          # every string has a German text (CI)
    python3 apps/haiku/tool/catalog_strings.py --list           # the strings, one per line
    python3 apps/haiku/tool/catalog_strings.py --catkeys en.catkeys --write de.catkeys --signature x-vnd....

The strings are those of B_TRANSLATE(...) and B_TRANSLATE_MARK(...) in apps/haiku/src (adjacent literals and
B_UTF8_ELLIPSIS joined, as the compiler does). German texts live in apps/haiku/locales/de.json (formal "Sie", the
wording of l10n/app_de.arb where the same English text exists there). With --catkeys, the English catalog keys that
collectcatkeys wrote are turned into the German catkeys file linkcatkeys compiles; it fails on a missing text.
"""
import argparse
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(os.path.dirname(ROOT))

MACRO = re.compile(r'B_TRANSLATE(?:_MARK)?\s*\(\s*((?:"(?:[^"\\]|\\.)*"\s*|B_UTF8_ELLIPSIS\s*)+)\)')
LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"|B_UTF8_ELLIPSIS')


def unescape_c(text):
    """C escapes of a source literal to the UTF-8 string they mean."""
    out = bytearray()
    i = 0
    raw = text.encode('utf-8')
    while i < len(raw):
        c = raw[i]
        if c != 0x5C:  # backslash
            out.append(c)
            i += 1
            continue
        n = chr(raw[i + 1])
        if n == 'x':
            j = i + 2
            while j < len(raw) and chr(raw[j]) in '0123456789abcdefABCDEF' and j < i + 4:
                j += 1
            out.append(int(raw[i + 2:j], 16))
            i = j
            continue
        out.extend({'n': b'\n', 't': b'\t', '"': b'"', '\\': b'\\', "'": b"'"}.get(n, n.encode()))
        i += 2
    return out.decode('utf-8')


def source_strings():
    strings = []
    src = os.path.join(ROOT, 'src')
    for name in sorted(os.listdir(src)):
        if not name.endswith('.cpp'):
            continue
        with open(os.path.join(src, name), encoding='utf-8') as f:
            text = f.read()
        for match in MACRO.finditer(text):
            value = ''
            for piece in LITERAL.finditer(match.group(1)):
                value += '\u2026' if piece.group(0) == 'B_UTF8_ELLIPSIS' else unescape_c(piece.group(1))
            if value not in strings:
                strings.append(value)
    return strings


def load_german():
    with open(os.path.join(ROOT, 'locales', 'de.json'), encoding='utf-8') as f:
        return json.load(f)


def catkeys_unescape(text):
    return text.replace('\\n', '\n').replace('\\t', '\t').replace('\\\\', '\\')


def catkeys_escape(text):
    return text.replace('\\', '\\\\').replace('\n', '\\n').replace('\t', '\\t')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true')
    parser.add_argument('--list', action='store_true')
    parser.add_argument('--catkeys')
    parser.add_argument('--write')
    parser.add_argument('--signature')
    args = parser.parse_args()
    german = load_german()

    if args.list:
        for s in source_strings():
            print(s)
        return 0

    if args.check:
        strings = source_strings()
        missing = [s for s in strings if not german.get(s)]
        unused = [s for s in german if s not in strings]
        for s in missing:
            print('MISSING %r' % s)
        for s in unused:
            print('UNUSED %r' % s)
        if missing:
            print('FAIL %d of %d strings have no German text in apps/haiku/locales/de.json' % (len(missing),
                len(strings)))
            return 1
        print('PASS %d strings, all with a German text' % len(strings))
        return 0

    if args.catkeys and args.write:
        with open(args.catkeys, encoding='utf-8') as f:
            lines = f.read().split('\n')
        header = lines[0].split('\t')
        fingerprint = header[3] if len(header) > 3 else '0'
        out = ['\t'.join(['1', 'german', args.signature or header[2], fingerprint])]
        missing = []
        for line in lines[1:]:
            if not line:
                continue
            parts = line.split('\t')
            source = catkeys_unescape(parts[0])
            text = german.get(source)
            if not text:
                missing.append(source)
                continue
            out.append('\t'.join([parts[0], parts[1], parts[2] if len(parts) > 2 else '', catkeys_escape(text)]))
        if missing:
            for s in missing:
                print('MISSING %r' % s)
            print('FAIL %d catalog keys have no German text' % len(missing))
            return 1
        with open(args.write, 'w', encoding='utf-8', newline='\n') as f:
            f.write('\n'.join(out) + '\n')
        print('PASS wrote %s with %d German texts' % (args.write, len(out) - 1))
        return 0

    parser.print_help()
    return 2


if __name__ == '__main__':
    sys.exit(main())
