#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes po/de.po from a template (exponential-app.pot) and build-aux/de_translations.py.
Usage: update_po.py <pot> <po>. Untranslated strings are reported and left empty (CI then fails)."""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from de_translations import DE  # noqa: E402


def unq(block):
    return "".join(re.findall(r'"((?:[^"\\]|\\.)*)"', block))


def q(s):
    return '"' + s + '"'


pot, out = sys.argv[1], sys.argv[2]
text = open(pot, encoding="utf-8").read()
entries = text.strip().split("\n\n")
res = ['# German translation of the Exponential GNOME app.\n'
       '# SPDX-License-Identifier: GPL-2.0-or-later\n'
       'msgid ""\nmsgstr ""\n'
       '"Project-Id-Version: exponential-app\\n"\n'
       '"Report-Msgid-Bugs-To: https://github.com/se7enxweb/exponential-app/issues\\n"\n'
       '"PO-Revision-Date: 2026-12-16 12:00+0000\\n"\n'
       '"Last-Translator: The Exponential Project\\n"\n'
       '"Language-Team: German\\n"\n'
       '"Language: de\\n"\n'
       '"MIME-Version: 1.0\\n"\n'
       '"Content-Type: text/plain; charset=UTF-8\\n"\n'
       '"Content-Transfer-Encoding: 8bit\\n"\n'
       '"Plural-Forms: nplurals=2; plural=(n != 1);\\n"\n']
missing = []
for e in entries[1:]:
    lines = e.split("\n")
    comments = [l for l in lines if l.startswith("#")]
    body = "\n".join(l for l in lines if not l.startswith("#"))
    m = re.search(r'^msgid ((?:".*"\n?)+)', body, re.M)
    if not m:
        continue
    mid = unq(m.group(1))
    p = re.search(r'^msgid_plural ((?:".*"\n?)+)', body, re.M)
    tr = DE.get(mid)
    block = "\n".join(c for c in comments if not c.startswith("#,")) + "\n" if comments else ""
    block += "msgid " + q(mid) + "\n"
    if p:
        block += "msgid_plural " + q(unq(p.group(1))) + "\n"
        a, b = tr if isinstance(tr, tuple) else ("", "")
        block += "msgstr[0] " + q(a) + "\nmsgstr[1] " + q(b) + "\n"
    else:
        block += "msgstr " + q(tr if isinstance(tr, str) else "") + "\n"
    if tr is None:
        missing.append(mid)
    res.append(block)
open(out, "w", encoding="utf-8").write("\n".join(res))
for m in missing:
    print("untranslated:", m)
print("%d strings, %d untranslated" % (len(entries) - 1, len(missing)))
