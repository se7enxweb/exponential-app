#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes the build-info file of spec S2 (build_info.json) from the project version and git; nothing is typed by hand.
Usage: build_info.py <version> <repository root> <output>"""
import datetime
import json
import os
import subprocess
import sys

version, repo, out = sys.argv[1], sys.argv[2], sys.argv[3]


def git(*args):
    try:
        return subprocess.run(["git", *args], cwd=repo, check=True, capture_output=True, text=True).stdout.strip()
    except (subprocess.CalledProcessError, FileNotFoundError):
        return ""


epoch = os.environ.get("SOURCE_DATE_EPOCH")
now = (datetime.datetime.fromtimestamp(int(epoch), datetime.timezone.utc) if epoch
       else datetime.datetime.now(datetime.timezone.utc)).replace(microsecond=0)
ref = os.environ.get("GITHUB_REF", "")
tag = ref[len("refs/tags/"):] if ref.startswith("refs/tags/") else (git("describe", "--tags", "--exact-match", "HEAD") or None)
branch = os.environ.get("GITHUB_HEAD_REF") or (os.environ.get("GITHUB_REF_NAME") if ref.startswith("refs/heads/") else None)
branch = branch or git("rev-parse", "--abbrev-ref", "HEAD")
if not branch or branch == "HEAD":
    remotes = [b.strip().split("/", 1)[-1] for b in git("branch", "-r", "--contains", "HEAD").splitlines() if "->" not in b]
    branch = "main" if "main" in remotes else (remotes[0] if remotes else None)
commit = (os.environ.get("GITHUB_SHA") or git("rev-parse", "HEAD"))[:7] or None
released = (git("log", "-1", "--format=%cs", tag) if tag else "") or now.date().isoformat()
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
}
with open(out, "w", encoding="utf-8") as f:
    json.dump(info, f, indent=2, ensure_ascii=False)
    f.write("\n")
