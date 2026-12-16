#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes the fastlane metadata folders (Google Play: supply, App Store: deliver) from store/metadata/*/listing.json."""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "store", "metadata")
OUT = os.path.join(ROOT, "store", "fastlane", "metadata")
PLAY_LOCALE = {"en-US": "en-US", "de-DE": "de-DE"}
APPLE_LOCALE = {"en-US": "en-US", "de-DE": "de-DE"}


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text.strip() + "\n")


for loc in sorted(os.listdir(SRC)):
    with open(os.path.join(SRC, loc, "listing.json"), encoding="utf-8") as f:
        m = json.load(f)
    p = os.path.join(OUT, "android", PLAY_LOCALE[loc])
    write(os.path.join(p, "title.txt"), m["name"])
    write(os.path.join(p, "short_description.txt"), m["short_description"][:80])
    write(os.path.join(p, "full_description.txt"), m["description"][:4000])
    write(os.path.join(p, "changelogs", "default.txt"), m["release_notes"][:500])
    a = os.path.join(OUT, "ios", APPLE_LOCALE[loc])
    write(os.path.join(a, "name.txt"), m["name"][:30])
    write(os.path.join(a, "subtitle.txt"), m["subtitle"][:30])
    write(os.path.join(a, "promotional_text.txt"), m["promotional_text"][:170])
    write(os.path.join(a, "description.txt"), m["description"][:4000])
    write(os.path.join(a, "keywords.txt"), m["keywords"][:100])
    write(os.path.join(a, "release_notes.txt"), m["release_notes"][:4000])
    write(os.path.join(a, "support_url.txt"), m["support_url"])
    write(os.path.join(a, "marketing_url.txt"), m["marketing_url"])
    write(os.path.join(a, "privacy_url.txt"), m["privacy_url"])
write(os.path.join(OUT, "ios", "copyright.txt"), "GPL-2.0-or-later, the Exponential project")
write(os.path.join(OUT, "ios", "primary_category.txt"), "PRODUCTIVITY")
write(os.path.join(OUT, "ios", "secondary_category.txt"), "NEWS")
print("fastlane metadata written to", os.path.relpath(OUT, ROOT))
