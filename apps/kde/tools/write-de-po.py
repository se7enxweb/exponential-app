#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes po/de/exponential-app-kde.po from po/exponential-app-kde.pot and tools/de_translations.py.
Exits non-zero (and lists them) when a string of the template has no German translation."""
import os
import re
import sys

sys.dont_write_bytecode = True

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from de_translations import DE  # noqa: E402

ROOT = os.path.dirname(HERE)
pot = open(os.path.join(ROOT, "po", "exponential-app-kde.pot"), encoding="utf-8").read()


def unquote(block):
    return "".join(re.findall(r'"((?:[^"\\]|\\.)*)"', block)).encode("utf-8").decode("unicode_escape").encode("latin-1").decode("utf-8")


def quote(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


out = ['# German translation of the Exponential App for KDE (formal "Sie").',
       "# SPDX-FileCopyrightText: 2026 7x and the Exponential contributors",
       "# SPDX-License-Identifier: GPL-2.0-or-later",
       'msgid ""', 'msgstr ""',
       '"Project-Id-Version: exponential-app-kde\\n"',
       '"Report-Msgid-Bugs-To: https://github.com/se7enxweb/exponential-app/issues\\n"',
       '"PO-Revision-Date: 2026-12-16 12:00+0000\\n"', '"Last-Translator: 7x <info@se7enx.com>\\n"',
       '"Language-Team: German\\n"', '"Language: de\\n"', '"MIME-Version: 1.0\\n"', '"Content-Type: text/plain; charset=UTF-8\\n"',
       '"Content-Transfer-Encoding: 8bit\\n"', '"Plural-Forms: nplurals=2; plural=(n != 1);\\n"', ""]
missing = []
for entry in pot.split("\n\n")[1:]:
    ctx = re.search(r'^msgctxt ((?:".*"\n?)+)', entry, re.M)
    mid = re.search(r'^msgid ((?:".*"\n?)+)', entry, re.M)
    mpl = re.search(r'^msgid_plural ((?:".*"\n?)+)', entry, re.M)
    if not mid:
        continue
    msgid = unquote(mid.group(1))
    plural = unquote(mpl.group(1)) if mpl else None
    flags = [l for l in entry.splitlines() if l.startswith("#,")]
    out += flags
    if ctx:
        out.append("msgctxt " + quote(unquote(ctx.group(1))))
    out.append("msgid " + quote(msgid))
    if plural:
        out.append("msgid_plural " + quote(plural))
        tr = DE.get((msgid, plural))
        if not tr:
            missing.append(msgid)
            tr = ("", "")
        out.append("msgstr[0] " + quote(tr[0]))
        out.append("msgstr[1] " + quote(tr[1]))
    else:
        tr = DE.get(msgid)
        if tr is None:
            missing.append(msgid)
            tr = ""
        out.append("msgstr " + quote(tr))
    out.append("")
os.makedirs(os.path.join(ROOT, "po", "de"), exist_ok=True)
with open(os.path.join(ROOT, "po", "de", "exponential-app-kde.po"), "w", encoding="utf-8") as f:
    f.write("\n".join(out))
if missing:
    print("FAIL: no German for:\n  " + "\n  ".join(missing))
    sys.exit(1)
print("PASS: po/de/exponential-app-kde.po complete")
