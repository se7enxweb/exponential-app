#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Renders the PNG sizes of the brand masters (design/brand/*.svg) into design/brand/png/. Needs ImageMagick.
set -euo pipefail
cd "$(dirname "$0")/../design/brand"
mkdir -p png
for name in mark mark-dark app-icon app-icon-dark; do
  for size in 16 32 48 64 128 180 192 256 512 1024; do
    magick -background none -density 384 "$name.svg" -resize "${size}x${size}" -strip "png/$name-$size.png"
  done
done
cp png/app-icon-1024.png app-icon-1024.png
cp png/app-icon-512.png app-icon-512.png
echo "PASS: $(ls png | wc -l) PNG files in design/brand/png"
