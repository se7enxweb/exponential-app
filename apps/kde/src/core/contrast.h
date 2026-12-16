// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QColor>
#include <optional>

namespace Exp::Contrast {

/** WCAG 2 relative luminance of an sRGB color. */
double relativeLuminance(const QColor &c);
/** WCAG 2 contrast ratio, 1..21. */
double ratio(const QColor &a, const QColor &b);

/**
 * docs/spec.md section 11: a brand color is shifted in tone (OKLCH lightness, hue and chroma kept as far as the gamut
 * allows) until it reaches `minimum` against `background`: darker on a light background, lighter on a dark one.
 * Returns nothing when no tone reaches it (the build fails then).
 */
std::optional<QColor> ensure(const QColor &color, const QColor &background, double minimum = 4.5);

} // namespace Exp::Contrast
