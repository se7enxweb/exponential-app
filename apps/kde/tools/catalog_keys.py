#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
# SPDX-License-Identifier: GPL-2.0-or-later
"""Prints the (context, id) pairs of a gettext catalog, sorted: CI compares the committed template with a fresh one
by its strings, not by bytes (xgettext versions wrap lines differently)."""
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read()
for entry in text.split("\n\n")[1:]:
    ctx = re.search(r'^msgctxt ((?:".*"\n?)+)', entry, re.M)
    mid = re.search(r'^msgid ((?:".*"\n?)+)', entry, re.M)
    if mid:
        j = lambda m: "".join(re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1))) if m else ""
        print(j(ctx) + "\x04" + j(mid))
