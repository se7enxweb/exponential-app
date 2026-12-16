// SPDX-License-Identifier: GPL-2.0-or-later
// Brand colors made accessible (docs/spec.md, section 11): the OKLCH lightness of a white-label color is shifted
// until it reaches 4.5:1. build-aux/brand_check.py runs the same algorithm at build time.

namespace Exp {

    public struct Rgb {
        public double r;
        public double g;
        public double b;

        public Rgb (double r, double g, double b) {
            this.r = r; this.g = g; this.b = b;
        }

        /** #RRGGBB (with or without #); false when it is not one. */
        public static bool parse (string? text, out Rgb rgb) {
            rgb = Rgb (0, 0, 0);
            if (text == null) return false;
            var t = text.strip ();
            if (t.has_prefix ("#")) t = t.substring (1);
            if (t.length != 6) return false;
            for (int i = 0; i < 6; i++) if (!t[i].isxdigit ()) return false;
            rgb = Rgb (hex2 (t, 0) / 255.0, hex2 (t, 2) / 255.0, hex2 (t, 4) / 255.0);
            return true;
        }

        private static int hex2 (string s, int at) {
            return s[at].xdigit_value () * 16 + s[at + 1].xdigit_value ();
        }

        /** Channels rounded to whole 0..255 steps, as a color written in hex. */
        public static Rgb parse_channels (double r, double g, double b) {
            return Rgb (Math.round (r * 255) / 255.0, Math.round (g * 255) / 255.0, Math.round (b * 255) / 255.0);
        }

        public string to_hex () {
            return "#%02X%02X%02X".printf (channel (r), channel (g), channel (b));
        }

        private static uint channel (double c) {
            return (uint) Math.round (c.clamp (0.0, 1.0) * 255.0);
        }
    }

    namespace Contrast {

        double to_linear (double c) {
            return c <= 0.04045 ? c / 12.92 : Math.pow ((c + 0.055) / 1.055, 2.4);
        }

        double from_linear (double c) {
            c = c.clamp (0.0, 1.0);
            return c <= 0.0031308 ? 12.92 * c : 1.055 * Math.pow (c, 1.0 / 2.4) - 0.055;
        }

        /** The dark-mode primary of design/tokens.json: each channel moved toward white, c + (1 - c) * amount. */
        public Rgb lighten (Rgb c, double amount = 0.45) {
            return Rgb.parse_channels (c.r + (1 - c.r) * amount, c.g + (1 - c.g) * amount, c.b + (1 - c.b) * amount);
        }

        /** WCAG 2 relative luminance. */
        public double luminance (Rgb c) {
            return 0.2126 * to_linear (c.r) + 0.7152 * to_linear (c.g) + 0.0722 * to_linear (c.b);
        }

        /** WCAG 2 contrast ratio, 1 to 21. */
        public double ratio (Rgb a, Rgb b) {
            var la = luminance (a);
            var lb = luminance (b);
            return (double.max (la, lb) + 0.05) / (double.min (la, lb) + 0.05);
        }

        void to_oklab (Rgb c, out double L, out double A, out double B) {
            var r = to_linear (c.r); var g = to_linear (c.g); var b = to_linear (c.b);
            var l = Math.cbrt (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
            var m = Math.cbrt (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
            var s = Math.cbrt (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
            L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
            A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
            B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
        }

        Rgb from_oklab (double L, double A, double B) {
            var l = Math.pow (L + 0.3963377774 * A + 0.2158037573 * B, 3);
            var m = Math.pow (L - 0.1055613458 * A - 0.0638541728 * B, 3);
            var s = Math.pow (L - 0.0894841775 * A - 1.2914855480 * B, 3);
            return Rgb (from_linear (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                        from_linear (-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                        from_linear (-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s));
        }

        /**
         * The color, darkened against a light background or lightened against a dark one, until it reaches the
         * ratio. False when no lightness reaches it.
         */
        public bool shift (Rgb color, Rgb against, double target, out Rgb result) {
            result = color;
            if (ratio (color, against) >= target) return true;
            double L, A, B;
            to_oklab (color, out L, out A, out B);
            var step = luminance (against) > 0.18 ? -0.005 : 0.005;
            while (L >= 0.0 && L <= 1.0) {
                L += step;
                var c = from_oklab (L, A, B);
                if (ratio (c, against) >= target) {
                    result = c;
                    return true;
                }
            }
            return false;
        }
    }
}
