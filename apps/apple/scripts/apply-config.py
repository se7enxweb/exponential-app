#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes Config/WhiteLabel.xcconfig from config/app.config.json (spec section 14).

With --check: exits 1 when the committed xcconfig does not match the configuration (CI)."""
import json
import pathlib
import re
import sys

here = pathlib.Path(__file__).resolve().parent.parent
root = here.parent.parent
config = json.loads((root / "config" / "app.config.json").read_text(encoding="utf-8"))
app = config.get("app", {})

apple = config.get("apple") or {}
# The native Apple app is its own App Store record next to the Flutter app (spec section 14, apple.*).
bundle_id = apple.get("nativeBundleId") or app.get("bundleId", "earth.exponential.app") + ".native"
name = app.get("name", "Exponential")
scheme = apple.get("nativeUrlScheme") or app.get("urlScheme", app.get("bundleId", "earth.exponential.app")) + ".native"
if not re.fullmatch(r"[a-z][a-z0-9_]*(\.[a-z0-9_]+)+", bundle_id):
    sys.exit(f"FAIL: app.bundleId {bundle_id!r} is not a valid bundle identifier")
if not re.fullmatch(r"[a-z][a-z0-9+.-]*", scheme):
    sys.exit(f"FAIL: app.urlScheme {scheme!r} is not a valid URL scheme")

text = f"""// SPDX-License-Identifier: GPL-2.0-or-later
//
// Generated from config/app.config.json by scripts/apply-config.py; CI checks that it matches.
// A white-label build changes config/app.config.json (and the icons), then runs the script.

APP_BUNDLE_ID = {bundle_id}
APP_DISPLAY_NAME = {name}
APP_URL_SCHEME = {scheme}
"""
target = here / "Config" / "WhiteLabel.xcconfig"
if "--check" in sys.argv:
    if target.read_text(encoding="utf-8") != text:
        sys.exit("FAIL: Config/WhiteLabel.xcconfig differs from config/app.config.json; run scripts/apply-config.py")
    print("PASS: Config/WhiteLabel.xcconfig matches config/app.config.json")
else:
    target.write_text(text, encoding="utf-8")
    print(f"PASS: wrote {target.relative_to(root)}")
