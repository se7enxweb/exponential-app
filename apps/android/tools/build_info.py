#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes build_info.json (spec S2) for the native Android app from version.properties, git and the version catalog.

The Gradle task sharedAssets runs it before every build and puts the file into the app's assets:
    python3 tools/build_info.py --out <folder>        (default: build/generated/sharedAssets)
Nothing in the output is typed by hand. Only tags of this app's own line (android-v*) count as its release."""
import datetime
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(os.path.dirname(HERE))
TAG_PREFIX = "android-v"

# Licenses of the libraries in gradle/libs.versions.toml, by the catalog's library key prefix.
LICENSES = [
    ("exponential-client", "MIT OR LGPL-2.1-or-later OR GPL-2.0-or-later", "https://github.com/se7enxweb/exponentialcms-client-kotlin"),
    ("androidx-", "Apache-2.0", "https://developer.android.com/jetpack/androidx"),
    ("compose-", "Apache-2.0", "https://developer.android.com/jetpack/compose"),
    ("coil-", "Apache-2.0", "https://github.com/coil-kt/coil"),
    ("okhttp", "Apache-2.0", "https://github.com/square/okhttp"),
    ("kotlinx-", "Apache-2.0", "https://github.com/Kotlin/kotlinx.serialization"),
]
EXTRA = [
    {"name": "Lucide icons", "version": None, "license": "ISC", "url": "https://lucide.dev"},
    {"name": "Kotlin standard library", "version": None, "license": "Apache-2.0", "url": "https://kotlinlang.org"},
]


def git(*args):
    try:
        return subprocess.run(["git", *args], cwd=REPO, check=True, capture_output=True, text=True).stdout.strip()
    except (subprocess.CalledProcessError, FileNotFoundError):
        return ""


def components():
    text = open(os.path.join(HERE, "gradle", "libs.versions.toml"), encoding="utf-8").read()
    versions = dict(re.findall(r'^(\w+)\s*=\s*"([^"]+)"', text.split("[libraries]")[0].split("[versions]")[1], re.M))
    result = []
    libraries = text.split("[libraries]")[1].split("[plugins]")[0]
    for key, module, ref in re.findall(r'^([\w-]+)\s*=\s*\{\s*module\s*=\s*"([^"]+)"(?:,\s*version\.ref\s*=\s*"(\w+)")?', libraries, re.M):
        if "test" in key or "mockwebserver" in key or key == "junit" or "tooling" in key:
            continue
        lic = next(((l, u) for prefix, l, u in LICENSES if key.startswith(prefix)), (None, None))
        version = versions.get(ref) if ref else ("BOM " + versions["composeBom"] if key.startswith("compose-") else None)
        result.append({"name": module, "version": version, "license": lic[0], "url": lic[1]})
    return sorted(result, key=lambda c: c["name"]) + EXTRA


def main():
    out = os.path.join(HERE, "app", "build", "generated", "sharedAssets")
    if "--out" in sys.argv:
        out = sys.argv[sys.argv.index("--out") + 1]
    props = dict(line.split("=", 1) for line in open(os.path.join(HERE, "version.properties"), encoding="utf-8").read().splitlines()
                 if "=" in line and not line.startswith("#"))
    version = props["versionName"].strip()

    now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
    ref = os.environ.get("GITHUB_REF", "")
    tag = ref[len("refs/tags/"):] if ref.startswith("refs/tags/" + TAG_PREFIX) else None
    if not tag:
        tag = next((t for t in git("tag", "--points-at", "HEAD").splitlines() if t.startswith(TAG_PREFIX)), None)
    branch = os.environ.get("GITHUB_HEAD_REF") or (os.environ.get("GITHUB_REF_NAME") if ref.startswith("refs/heads/") else None)
    branch = branch or git("rev-parse", "--abbrev-ref", "HEAD")
    if not branch or branch == "HEAD":
        branch = None
    commit = (os.environ.get("GITHUB_SHA") or git("rev-parse", "HEAD"))[:7] or None
    released = now.date().isoformat()
    if tag:
        released = git("log", "-1", "--format=%cs", tag) or released
    contributors = sorted({n for n in git("log", "--format=%an").splitlines() if n and "[bot]" not in n}) or ["7x"]

    info = {
        "version": version,
        "line": ".".join(version.split(".")[:2]),
        "branch": branch,
        "commit": commit,
        "tag": tag,
        "released": released,
        "buildDate": now.isoformat().replace("+00:00", "Z"),
        "contributors": contributors,
        "components": components(),
    }
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "build_info.json"), "w", encoding="utf-8") as f:
        json.dump(info, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print("PASS: build_info.json", json.dumps({k: info[k] for k in ("version", "branch", "commit", "tag")}))


main()
