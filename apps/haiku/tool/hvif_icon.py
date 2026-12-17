#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Writes the Haiku vector icon (HVIF) of the Exponential mark as rdef hex, from the geometry of design/brand/mark.svg.

The mark is two squares: the back one white with a dark outline, the front one in the brand color with a dark
outline. HVIF draws in a 64 x 64 space; the SVG's 1024 viewBox and its transform translate(152 152) scale(15.3)
are mapped into it. A white label passes another front color:

    python3 apps/haiku/tool/hvif_icon.py [--primary '#F15A28'] [--check apps/haiku/data/Exponential.rdef]

With --check it fails when the rdef does not carry the icon this script writes (CI runs that).
"""
import argparse
import re
import sys

STYLE_SOLID_COLOR_NO_ALPHA = 3
PATH_FLAG_CLOSED = 1 << 1
PATH_FLAG_NO_CURVES = 1 << 3
SHAPE_TYPE_PATH_SOURCE = 10


def coord(value):
    """HVIF coordinate: one byte for whole numbers in -32..95, else two bytes (value + 128) * 102."""
    if value == int(value) and -32 <= value <= 95:
        return bytes([int(value) + 32])
    scaled = int(round((value + 128.0) * 102.0))
    return bytes([0x80 | (scaled >> 8), scaled & 0xFF])


def to_icon(x, y):
    return (152 + 15.3 * x) / 16.0, (152 + 15.3 * y) / 16.0


def rect(x1, y1, x2, y2):
    (ax, ay), (bx, by) = to_icon(x1, y1), to_icon(x2, y2)
    return [(ax, ay), (bx, ay), (bx, by), (ax, by)]


def hvif(primary):
    dark = (0x23, 0x1F, 0x20)
    white = (0xFF, 0xFF, 0xFF)
    front = tuple(int(primary.lstrip('#')[i:i + 2], 16) for i in (0, 2, 4))
    styles = [dark, white, front]
    paths = [
        rect(0, 0, 35.85, 36.89),         # back square, outline
        rect(2, 2, 33.85, 34.89),         # back square, white
        rect(13.65, 13.12, 46.19, 45.66), # front square, outline
        rect(15.65, 15.12, 44.19, 43.66), # front square, brand color
    ]
    shapes = [(0, 0), (1, 1), (0, 2), (2, 3)]  # (style, path), back to front
    out = bytearray(b'ncif')
    out.append(len(styles))
    for color in styles:
        out.append(STYLE_SOLID_COLOR_NO_ALPHA)
        out.extend(color)
    out.append(len(paths))
    for points in paths:
        out.append(PATH_FLAG_CLOSED | PATH_FLAG_NO_CURVES)
        out.append(len(points))
        for x, y in points:
            out.extend(coord(x))
            out.extend(coord(y))
    out.append(len(shapes))
    for style, path in shapes:
        out.append(SHAPE_TYPE_PATH_SOURCE)
        out.append(style)
        out.append(1)
        out.append(path)
        out.append(0)
    return bytes(out)


def rdef_block(data):
    hexed = data.hex().upper()
    lines = ['\t$"%s"' % hexed[i:i + 64] for i in range(0, len(hexed), 64)]
    return 'resource vector_icon {\n' + '\n'.join(lines) + '\n};\n'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--primary', default='#F15A28')
    parser.add_argument('--check')
    args = parser.parse_args()
    block = rdef_block(hvif(args.primary))
    if args.check:
        with open(args.check, encoding='utf-8') as f:
            text = f.read()
        found = re.search(r'resource vector_icon \{.*?\};\n', text, re.S)
        if not found or found.group(0) != block:
            print('FAIL %s does not carry the icon of the mark; paste:\n%s' % (args.check, block))
            return 1
        print('PASS the vector icon of %s is the mark' % args.check)
        return 0
    sys.stdout.write(block)
    return 0


if __name__ == '__main__':
    sys.exit(main())
