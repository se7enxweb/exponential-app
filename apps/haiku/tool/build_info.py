#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes build_info.json for the Haiku app (spec S2) from apps/haiku/VERSION and git. Nothing is typed by hand.

    python3 apps/haiku/tool/build_info.py <output.json>

CMake builds it into the app with -DEXP_BUILD_INFO=<output.json>. The release tag of this app is haiku-v<version>
(spec 20); any other tag on the commit is not this app's release.
"""
import datetime
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(os.path.dirname(ROOT))


def git(*args):
    try:
        return subprocess.run(["git", *args], cwd=REPO, check=True, capture_output=True, text=True).stdout.strip()
    except (subprocess.CalledProcessError, FileNotFoundError):
        return ""


with open(os.path.join(ROOT, "VERSION"), encoding="utf-8") as f:
    version = f.read().strip()

now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
ref = os.environ.get("GITHUB_REF", "")
tag = ref[len("refs/tags/"):] if ref.startswith("refs/tags/") else None
if not tag:
    tags = [t for t in git("tag", "--points-at", "HEAD").splitlines() if t.startswith("haiku-v")]
    tag = tags[0] if tags else None
if tag and not tag.startswith("haiku-v"):
    tag = None
branch = os.environ.get("GITHUB_HEAD_REF") or (os.environ.get("GITHUB_REF_NAME") if ref.startswith("refs/heads/") else None)
branch = branch or git("rev-parse", "--abbrev-ref", "HEAD")
if not branch or branch == "HEAD":
    remotes = [b.strip().split("/", 1)[-1] for b in git("branch", "-r", "--contains", "HEAD").splitlines() if "->" not in b]
    branch = "main" if "main" in remotes else (remotes[0] if remotes else "")
commit = (os.environ.get("GITHUB_SHA") or git("rev-parse", "HEAD"))[:7]
released = now.date().isoformat()
if tag:
    released = git("log", "-1", "--format=%cs", tag) or released
contributors = sorted({n for n in git("log", "--format=%an").splitlines() if n and "[bot]" not in n})

info = {
    "version": version,
    "line": ".".join(version.split(".")[:2]),
    "branch": branch,
    "commit": commit,
    "tag": tag,
    "released": released,
    "buildDate": now.isoformat().replace("+00:00", "Z"),
    "contributors": contributors or ["7x"],
}
out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "build_info.json")
with open(out, "w", encoding="utf-8", newline="\n") as f:
    json.dump(info, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(json.dumps(info))
