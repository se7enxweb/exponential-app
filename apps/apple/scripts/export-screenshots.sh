#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copies the screenshot attachments of a test result bundle into a fastlane screenshots folder:
#   scripts/export-screenshots.sh <result.xcresult> <out dir> <display prefix>
set -euo pipefail
result="$1"; out="$2"; prefix="$3"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
xcrun xcresulttool export attachments --path "$result" --output-path "$tmp"
python3 - "$tmp" "$out" "$prefix" <<'PY'
import json, os, shutil, sys
tmp, out, prefix = sys.argv[1:4]
manifest = json.load(open(os.path.join(tmp, "manifest.json")))
count = 0
for test in manifest:
    for a in test.get("attachments", []):
        name = a.get("suggestedHumanReadableName", "")
        stem = name.split("_")[0] if name else ""
        if not stem[:2].isdigit():
            continue
        shutil.copy(os.path.join(tmp, a["exportedFileName"]), os.path.join(out, f"{prefix}-{stem}.png"))
        count += 1
print(f"PASS: {count} screenshots into {out}")
PY
