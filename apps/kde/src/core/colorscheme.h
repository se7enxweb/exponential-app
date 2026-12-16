// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QByteArray>
#include <QColor>
#include <QString>

namespace Exp::ColorScheme {

enum class Variant { Light, Dark, HighContrast };

/** The colors of design/tokens.json for one variant, with the brand primary made accessible (spec 11). */
struct Palette {
    QColor background, surface, surfaceRaised, surfaceSunken, border, textPrimary, textSecondary, textOnPrimary, primary,
        success, warning, danger, info, focus;
    bool valid = false;
};

Palette fromTokens(const QByteArray &tokensJson, Variant variant, const QColor &brandPrimary);

/**
 * A KDE color scheme (the .colors format KColorScheme reads) of a palette: how a Kirigami app takes the design tokens
 * while staying a native Plasma citizen (header, view, button, selection, tooltip and complementary groups).
 */
QString toKdeColorScheme(const Palette &p, const QString &name);

QString variantName(Variant v);

} // namespace Exp::ColorScheme
