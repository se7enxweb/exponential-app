#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Generates the MSIX visual assets of the Windows app from the brand masters (spec section 11, Brand masters):
tiles and the Store logo from design/brand/png/app-icon-1024.png (the mark on white), the taskbar and Start icons
without a plate from mark-dark-1024.png (dark theme) and mark-1024.png (light theme, "lightunplated").

White label: replace design/brand, then run (needs Pillow: pip install pillow):
    python3 tool/gen_assets.py
Writes src/Exponential.Windows/Assets/*.png (committed) and the app.ico of the executable.
"""
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(os.path.dirname(ROOT))
OUT = os.path.join(ROOT, "src", "Exponential.Windows", "Assets")

# name: (source, width, height, icon share of the height); scale-200 assets as Partner Center expects
ASSETS = {
    "Square44x44Logo.scale-200.png": ("app-icon", 88, 88, 1.0),
    "Square44x44Logo.targetsize-24_altform-unplated.png": ("mark-dark", 24, 24, 1.0),
    "Square44x44Logo.targetsize-48_altform-unplated.png": ("mark-dark", 48, 48, 1.0),
    "Square44x44Logo.targetsize-256_altform-unplated.png": ("mark-dark", 256, 256, 1.0),
    "Square44x44Logo.targetsize-24_altform-lightunplated.png": ("mark", 24, 24, 1.0),
    "Square44x44Logo.targetsize-48_altform-lightunplated.png": ("mark", 48, 48, 1.0),
    "Square44x44Logo.targetsize-256_altform-lightunplated.png": ("mark", 256, 256, 1.0),
    "Square150x150Logo.scale-200.png": ("app-icon", 300, 300, 0.66),
    "Wide310x150Logo.scale-200.png": ("app-icon", 620, 300, 0.66),
    "LargeTile.scale-200.png": ("app-icon", 620, 620, 0.66),
    "SmallTile.scale-200.png": ("app-icon", 142, 142, 0.8),
    "StoreLogo.png": ("app-icon", 50, 50, 1.0),
    "StoreLogo.scale-200.png": ("app-icon", 100, 100, 1.0),
    "SplashScreen.scale-200.png": ("mark", 1240, 600, 0.5),
    "AppIcon.png": ("app-icon", 256, 256, 1.0),
}


def main():
    sources = {k: Image.open(os.path.join(REPO, "design", "brand", "png", f"{k}-1024.png")).convert("RGBA") for k in ("app-icon", "mark", "mark-dark")}
    os.makedirs(OUT, exist_ok=True)
    for name, (source, w, h, share) in ASSETS.items():
        src = sources[source]
        canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        size = max(1, int(min(w, h) * share))
        icon = src.resize((size, size), Image.LANCZOS)
        canvas.paste(icon, ((w - size) // 2, (h - size) // 2), icon)
        canvas.save(os.path.join(OUT, name), optimize=True)
    sources["app-icon"].save(os.path.join(OUT, "app.ico"), sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    print(f"PASS: {len(ASSETS)} assets and app.ico in {os.path.relpath(OUT, REPO)}")


if __name__ == "__main__":
    main()
