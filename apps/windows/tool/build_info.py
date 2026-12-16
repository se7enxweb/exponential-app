#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes src/Exponential.Windows/build_info.json (spec S2) from Directory.Build.props and git.

Run before every build (CI does). Nothing in the output is typed by hand:
    python tool/build_info.py
"""
import datetime
import json
import os
import re
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(os.path.dirname(ROOT))


def git(*args):
    try:
        return subprocess.run(["git", *args], cwd=REPO, check=True, capture_output=True, text=True).stdout.strip()
    except (subprocess.CalledProcessError, FileNotFoundError):
        return ""


with open(os.path.join(ROOT, "Directory.Build.props"), encoding="utf-8") as f:
    version = re.search(r"<Version>([0-9]+\.[0-9]+\.[0-9]+)</Version>", f.read()).group(1)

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
out = os.path.join(ROOT, "src", "Exponential.Windows", "build_info.json")
with open(out, "w", encoding="utf-8", newline="\n") as f:
    json.dump(info, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(json.dumps(info))
