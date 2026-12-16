// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "contrast.h"

#include <algorithm>
#include <cmath>

namespace Exp::Contrast {

namespace {

double toLinear(double c)
{
    return c <= 0.04045 ? c / 12.92 : std::pow((c + 0.055) / 1.055, 2.4);
}

double toGamma(double c)
{
    return c <= 0.0031308 ? 12.92 * c : 1.055 * std::pow(c, 1.0 / 2.4) - 0.055;
}

struct Lab {
    double L, a, b;
};

Lab toOklab(const QColor &c)
{
    const double r = toLinear(c.redF()), g = toLinear(c.greenF()), b = toLinear(c.blueF());
    const double l = std::cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const double m = std::cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const double s = std::cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return {0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s};
}

// Returns false when the color is outside sRGB.
bool fromOklab(const Lab &lab, double rgb[3])
{
    const double l = std::pow(lab.L + 0.3963377774 * lab.a + 0.2158037573 * lab.b, 3);
    const double m = std::pow(lab.L - 0.1055613458 * lab.a - 0.0638541728 * lab.b, 3);
    const double s = std::pow(lab.L - 0.0894841775 * lab.a - 1.2914855480 * lab.b, 3);
    rgb[0] = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s;
    rgb[1] = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s;
    rgb[2] = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s;
    const double eps = 1e-6;
    return std::all_of(rgb, rgb + 3, [&](double v) { return v >= -eps && v <= 1 + eps; });
}

QColor fromLch(double L, double C, double h)
{
    // Reduce chroma until the color fits the sRGB gamut (keeps hue and lightness).
    double rgb[3];
    bool fits = false;
    for (double chroma = C; chroma >= 0 && !fits; chroma -= 0.002)
        fits = fromOklab({L, chroma * std::cos(h), chroma * std::sin(h)}, rgb);
    if (!fits)
        fromOklab({L, 0, 0}, rgb); // gray of the same lightness; clamped below
    auto ch = [](double v) { return std::clamp(toGamma(std::clamp(v, 0.0, 1.0)), 0.0, 1.0); };
    return QColor::fromRgbF(float(ch(rgb[0])), float(ch(rgb[1])), float(ch(rgb[2])));
}

} // namespace

double relativeLuminance(const QColor &c)
{
    return 0.2126 * toLinear(c.redF()) + 0.7152 * toLinear(c.greenF()) + 0.0722 * toLinear(c.blueF());
}

double ratio(const QColor &a, const QColor &b)
{
    const double la = relativeLuminance(a), lb = relativeLuminance(b);
    return (std::max(la, lb) + 0.05) / (std::min(la, lb) + 0.05);
}

std::optional<QColor> ensure(const QColor &color, const QColor &background, double minimum)
{
    if (ratio(color, background) >= minimum)
        return color;
    const Lab lab = toOklab(color);
    const double C = std::hypot(lab.a, lab.b);
    const double h = std::atan2(lab.b, lab.a);
    const bool darken = relativeLuminance(background) > 0.18;
    for (double L = lab.L; L >= 0.0 && L <= 1.0; L += darken ? -0.005 : 0.005) {
        const QColor candidate = fromLch(L, C, h);
        if (ratio(candidate, background) >= minimum)
            return candidate;
    }
    return std::nullopt;
}

} // namespace Exp::Contrast
