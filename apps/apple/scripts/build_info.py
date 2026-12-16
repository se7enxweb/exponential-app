#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes build_info.json (spec S2) for the Apple app from Config/Version.xcconfig, git and Package.resolved.

The Xcode build runs it before every build and writes into the app bundle:
    python3 scripts/build_info.py --out <folder>        (default: App/Generated)
Nothing in the output is typed by hand. The license text is bundled separately (project.yml: ../../LICENSE)."""
import datetime
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(os.path.dirname(HERE))

# Licenses of the packages the app can link; a package not listed shows its repository instead.
KNOWN_LICENSES = {
    "exponentialcms-client-swift": "MIT OR LGPL-2.1-or-later OR GPL-2.0-or-later",
}


def git(*args):
    try:
        return subprocess.run(["git", *args], cwd=REPO, check=True, capture_output=True, text=True).stdout.strip()
    except (subprocess.CalledProcessError, FileNotFoundError):
        return ""


def main():
    out = os.path.join(HERE, "App", "Generated")
    if "--out" in sys.argv:
        out = sys.argv[sys.argv.index("--out") + 1]

    with open(os.path.join(HERE, "Config", "Version.xcconfig"), encoding="utf-8") as f:
        version = re.search(r"^MARKETING_VERSION\s*=\s*([0-9]+\.[0-9]+\.[0-9]+)", f.read(), re.M).group(1)

    now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
    ref = os.environ.get("GITHUB_REF", "")
    tag = ref[len("refs/tags/"):] if ref.startswith("refs/tags/") else (git("describe", "--tags", "--exact-match", "HEAD") or None)
    branch = os.environ.get("GITHUB_HEAD_REF") or (os.environ.get("GITHUB_REF_NAME") if ref.startswith("refs/heads/") else None)
    branch = branch or git("rev-parse", "--abbrev-ref", "HEAD")
    if not branch or branch == "HEAD":
        branch = None
    commit = (os.environ.get("GITHUB_SHA") or git("rev-parse", "HEAD"))[:7] or None
    released = now.date().isoformat()
    if tag:
        released = git("log", "-1", "--format=%cs", tag) or released
    contributors = sorted({n for n in git("log", "--format=%an").splitlines() if n and "[bot]" not in n})

    components = []
    resolved = os.path.join(HERE, "Packages", "ExponentialKit", "Package.resolved")
    if os.path.exists(resolved):
        with open(resolved, encoding="utf-8") as f:
            for pin in json.load(f).get("pins", []):
                name = pin.get("identity") or pin.get("package")
                url = re.sub(r"\.git$", "", pin.get("location", ""))
                components.append({
                    "name": name,
                    "version": pin.get("state", {}).get("version"),
                    "url": url or None,
                    "license": KNOWN_LICENSES.get(name),
                })

    info = {
        "version": version,
        "line": ".".join(version.split(".")[:2]),
        "branch": branch,
        "commit": commit,
        "tag": tag,
        "released": released,
        "buildDate": now.isoformat().replace("+00:00", "Z"),
        "contributors": contributors,
        "components": sorted(components, key=lambda c: c["name"]),
    }
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "build_info.json"), "w", encoding="utf-8") as f:
        json.dump(info, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print("PASS: build_info.json", json.dumps({k: info[k] for k in ("version", "branch", "commit", "tag")}))


main()
