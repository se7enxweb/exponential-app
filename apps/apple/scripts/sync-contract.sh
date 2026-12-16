#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Copies the shared contract of the repository into the Swift package, so every platform sends the same GraphQL
# documents (spec 5.2). With --check: exit 1 when the copies differ from the repository (CI).
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
root="$(cd "$here/../.." && pwd)"
src="$root/contract/graphql"
dst="$here/Packages/ExponentialKit/Sources/ExpCore/Resources/graphql"

if [[ "${1:-}" == "--check" ]]; then
  if diff -r "$src" "$dst" >/dev/null; then
    echo "PASS: contract/graphql and the package copy are identical"
  else
    diff -r "$src" "$dst" || true
    echo "FAIL: run apps/apple/scripts/sync-contract.sh and commit the result" >&2
    exit 1
  fi
  exit 0
fi

mkdir -p "$dst"
for f in "$src"/*.graphql; do
  cp -f "$f" "$dst/"
done
echo "PASS: copied $(ls "$src"/*.graphql | wc -l) GraphQL documents into $dst"
