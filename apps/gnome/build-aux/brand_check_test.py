#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""The build-time brand check accepts the default brand, shifts a pale color and refuses a color that is no color."""
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CHECK = os.path.join(HERE, "brand_check.py")


def run(primary):
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, dir=os.environ.get("MESON_BUILD_ROOT")) as f:
        json.dump({"brand": {"primary": primary}}, f)
    try:
        return subprocess.run([sys.executable, CHECK, f.name], capture_output=True, text=True)
    finally:
        os.unlink(f.name)


ok = run("#1F5FD6")
assert ok.returncode == 0 and "light #1F5FD6" in ok.stdout, ok
pale = run("#FFFF00")
assert pale.returncode == 0 and "light #FFFF00" not in pale.stdout, pale
bad = run("blue")
assert bad.returncode == 1 and "not a #RRGGBB" in bad.stderr, bad
print("PASS brand check")
