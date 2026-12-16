#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Builds and tests the GNOME app inside a container with the dependencies (CI and local use).
# Usage: build-aux/container-build.sh [builddir]   (run from apps/gnome)
set -euo pipefail
builddir="${1:-build}"
if [ ! -d "$builddir" ]; then
  meson setup "$builddir" --prefix=/usr
fi
meson compile -C "$builddir"
meson test -C "$builddir" --no-suite exponentialcms-client --print-errorlogs
