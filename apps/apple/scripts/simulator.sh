#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Prints an xcodebuild destination for an available iPhone simulator of the newest iOS runtime (CI).
set -euo pipefail
xcrun simctl list devices available -j | python3 -c '
import json, re, sys
data = json.load(sys.stdin)["devices"]
best = None
for runtime, devices in data.items():
    m = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not m:
        continue
    version = (int(m.group(1)), int(m.group(2)))
    for d in devices:
        if d["name"].startswith("iPhone") and (best is None or version > best[0]):
            best = (version, d["udid"])
if best is None:
    sys.exit("FAIL: no iPhone simulator available")
print(f"platform=iOS Simulator,id={best[1]}")
'
