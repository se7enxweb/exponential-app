#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Build-time check of a white-label configuration (docs/spec.md, sections 11 and 14).

Reads the configuration, takes brand.primary and applies the tone shift of the app (src/contrast.vala, the same
algorithm): the OKLCH lightness is moved in steps of 0.005 until the color reaches 4.5:1 against the light surface
(#FFFFFF, darkening) and the dark surface (#0E1116, lightening), and until white text on it reaches 4.5:1. The build
fails when the color cannot be parsed or no shift reaches the ratio. Prints the shifted colors."""
import json
import math
import re
import sys


def srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def lin_to_srgb(c):
    c = max(0.0, min(1.0, c))
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def parse(hexcolor):
    m = re.fullmatch(r"#?([0-9a-fA-F]{6})", hexcolor or "")
    if not m:
        raise ValueError("brand.primary %r is not a #RRGGBB color" % hexcolor)
    v = m.group(1)
    return tuple(int(v[i:i + 2], 16) / 255 for i in (0, 2, 4))


def fmt(rgb):
    return "#%02X%02X%02X" % tuple(round(max(0, min(1, c)) * 255) for c in rgb)


def luminance(rgb):
    r, g, b = (srgb_to_lin(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    la, lb = luminance(a), luminance(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def to_oklab(rgb):
    r, g, b = (srgb_to_lin(c) for c in rgb)
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l, m, s = (math.copysign(abs(x) ** (1 / 3), x) for x in (l, m, s))
    return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


def from_oklab(lab):
    L, a, b = lab
    l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3
    m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3
    s = (L - 0.0894841775 * a - 1.2914855480 * b) ** 3
    return tuple(lin_to_srgb(x) for x in (
        4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
        -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
        -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))


def shift(rgb, against, ratio=4.5):
    """Moves the OKLCH lightness away from `against` until the contrast is reached; None when it cannot be."""
    if contrast(rgb, against) >= ratio:
        return rgb
    L, a, b = to_oklab(rgb)
    step = -0.005 if luminance(against) > 0.18 else 0.005
    while 0.0 <= L <= 1.0:
        L += step
        c = from_oklab((L, a, b))
        if contrast(c, against) >= ratio:
            return c
    return None


def main():
    cfg = json.load(open(sys.argv[1], encoding="utf-8"))
    primary = parse(((cfg.get("brand") or {}).get("primary")) or "#1F5FD6")
    white, light_bg, dark_bg = (1, 1, 1), parse("#FFFFFF"), parse("#0E1116")
    light = shift(primary, light_bg)
    dark = shift(tuple(round((c + (1 - c) * 0.45) * 255) / 255 for c in primary), dark_bg)  # tokens.json dark rule
    bg = shift(primary, white)  # white text on the accent background
    if light is None or dark is None or bg is None:
        sys.stderr.write("brand.primary %s cannot reach 4.5:1 contrast\n" % fmt(primary))
        return 1
    print("brand.primary %s -> light %s, dark %s, accent background %s" % (fmt(primary), fmt(light), fmt(dark), fmt(bg)))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError, json.JSONDecodeError) as e:
        sys.stderr.write(str(e) + "\n")
        sys.exit(1)
