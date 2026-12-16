#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes assets/build/build_info.json (spec S2) from pubspec.yaml and git, and bundles the license text.

Run before every build (CI does). Nothing in the output is typed by hand:
    python3 tool/build_info.py
"""
import datetime
import json
import os
import re
import shutil
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(os.path.dirname(ROOT))


def git(*args):
    try:
        return subprocess.run(["git", *args], cwd=REPO, check=True, capture_output=True, text=True).stdout.strip()
    except (subprocess.CalledProcessError, FileNotFoundError):
        return ""


with open(os.path.join(ROOT, "pubspec.yaml"), encoding="utf-8") as f:
    version = re.search(r"^version:\s*([0-9]+\.[0-9]+\.[0-9]+)", f.read(), re.M).group(1)

now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
ref = os.environ.get("GITHUB_REF", "")
tag = ref[len("refs/tags/"):] if ref.startswith("refs/tags/") else (git("describe", "--tags", "--exact-match", "HEAD") or None)
branch = os.environ.get("GITHUB_HEAD_REF") or (os.environ.get("GITHUB_REF_NAME") if ref.startswith("refs/heads/") else None)
branch = branch or git("rev-parse", "--abbrev-ref", "HEAD")
if not branch or branch == "HEAD":
    remotes = [b.strip().split("/", 1)[-1] for b in git("branch", "-r", "--contains", "HEAD").splitlines() if "->" not in b]
    branch = "main" if "main" in remotes else (remotes[0] if remotes else None)
commit = (os.environ.get("GITHUB_SHA") or git("rev-parse", "HEAD"))[:7] or None
released = now.date().isoformat()
if tag:
    d = git("log", "-1", "--format=%cs", tag)
    released = d or released
contributors = sorted({n for n in git("log", "--format=%an").splitlines() if n and "[bot]" not in n})

info = {
    "version": version,
    "line": ".".join(version.split(".")[:2]),
    "branch": branch,
    "commit": commit,
    "tag": tag,
    "released": released,
    "buildDate": now.isoformat().replace("+00:00", "Z"),
    "contributors": contributors,
}
os.makedirs(os.path.join(ROOT, "assets", "build"), exist_ok=True)
with open(os.path.join(ROOT, "assets", "build", "build_info.json"), "w", encoding="utf-8") as f:
    json.dump(info, f, indent=2, ensure_ascii=False)
    f.write("\n")
os.makedirs(os.path.join(ROOT, "assets", "legal"), exist_ok=True)
shutil.copyfile(os.path.join(REPO, "LICENSE"), os.path.join(ROOT, "assets", "legal", "LICENSE.txt"))
print(json.dumps(info))
