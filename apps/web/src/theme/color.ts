// SPDX-License-Identifier: GPL-2.0-or-later
// Contrast (WCAG 2.x) and the tone shift of spec section 11: a brand color that does not reach the needed contrast
// is made lighter or darker in OKLCH (hue and chroma kept, chroma reduced only to stay inside sRGB) until it does.

export type Rgb = [number, number, number];

export function hexToRgb(hex: string): Rgb {
  const m = /^#?([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(hex.trim());
  if (!m) throw new TypeError(`not a #RRGGBB color: ${hex}`);
  return [parseInt(m[1]!, 16) / 255, parseInt(m[2]!, 16) / 255, parseInt(m[3]!, 16) / 255];
}

export function rgbToHex([r, g, b]: Rgb): string {
  const c = (v: number) => Math.round(Math.min(1, Math.max(0, v)) * 255).toString(16).padStart(2, '0');
  return `#${c(r)}${c(g)}${c(b)}`.toUpperCase();
}

const toLinear = (c: number) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
const fromLinear = (c: number) => (c <= 0.0031308 ? 12.92 * c : 1.055 * c ** (1 / 2.4) - 0.055);

export function luminance(hex: string): number {
  const [r, g, b] = hexToRgb(hex).map(toLinear) as Rgb;
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

export function contrast(a: string, b: string): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x) as [number, number];
  return (hi + 0.05) / (lo + 0.05);
}

type Oklch = [number, number, number];

export function hexToOklch(hex: string): Oklch {
  const [r, g, b] = hexToRgb(hex).map(toLinear) as Rgb;
  const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  const L = 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s;
  const A = 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s;
  const B = 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s;
  return [L, Math.hypot(A, B), Math.atan2(B, A)];
}

function oklchToRgb([L, C, h]: Oklch): Rgb {
  const A = C * Math.cos(h);
  const B = C * Math.sin(h);
  const l = (L + 0.3963377774 * A + 0.2158037573 * B) ** 3;
  const m = (L - 0.1055613458 * A - 0.0638541728 * B) ** 3;
  const s = (L - 0.0894841775 * A - 1.291485548 * B) ** 3;
  return [
    4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s,
  ];
}

export function oklchToHex(lch: Oklch): string {
  // reduce chroma until the color is inside sRGB
  const h = lch[2];
  let [L, C] = lch;
  for (let i = 0; i < 40; i++) {
    const rgb = oklchToRgb([L, C, h]);
    if (rgb.every((v) => v >= -0.0005 && v <= 1.0005)) return rgbToHex(rgb.map(fromLinear) as Rgb);
    C *= 0.92;
  }
  L = Math.min(1, Math.max(0, L));
  return rgbToHex(oklchToRgb([L, 0, h]).map(fromLinear) as Rgb);
}

/**
 * The color, made lighter or darker in OKLCH lightness until it reaches `ratio` against `against`. The direction is
 * the one that can reach it (darker on a light background, lighter on a dark one).
 */
export function ensureContrast(color: string, against: string, ratio = 4.5): string {
  if (contrast(color, against) >= ratio) return color.toUpperCase();
  const [L, C, h] = hexToOklch(color);
  const darker = luminance(against) > 0.18;
  for (let step = 1; step <= 100; step++) {
    const nextL = darker ? L - step * 0.01 : L + step * 0.01;
    if (nextL < 0 || nextL > 1) break;
    const candidate = oklchToHex([nextL, C, h]);
    if (contrast(candidate, against) >= ratio) return candidate;
  }
  return darker ? '#000000' : '#FFFFFF';
}

/** The text color (white or near black) with the better contrast on a fill. */
export function onColor(fill: string, light = '#FFFFFF', dark = '#0E1116'): string {
  return contrast(fill, light) >= contrast(fill, dark) ? light : dark;
}

/** Spec design/tokens.json: the dark-mode primary is the brand primary lightened 45 % toward white per channel. */
export function darkPrimaryOf(primary: string): string {
  const [r, g, b] = hexToRgb(primary);
  return rgbToHex([r + (1 - r) * 0.45, g + (1 - g) * 0.45, b + (1 - b) * 0.45]);
}
