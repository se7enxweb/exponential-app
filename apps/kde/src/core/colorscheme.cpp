// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "colorscheme.h"
#include "contrast.h"

#include <QJsonDocument>
#include <QJsonObject>

namespace Exp::ColorScheme {

namespace {

QColor token(const QJsonObject &group, const char *name, const QColor &fallback)
{
    const auto v = group.value(QLatin1String(name)).toObject().value(QStringLiteral("$value")).toString();
    if (v.startsWith(QLatin1Char('#')))
        return QColor(v);
    return fallback; // a reference such as {brand.primary} is resolved by the caller
}

QString rgb(const QColor &c)
{
    return QStringLiteral("%1,%2,%3").arg(c.red()).arg(c.green()).arg(c.blue());
}

QColor mix(const QColor &a, const QColor &b, double t)
{
    return QColor::fromRgbF(float(a.redF() * (1 - t) + b.redF() * t), float(a.greenF() * (1 - t) + b.greenF() * t),
                            float(a.blueF() * (1 - t) + b.blueF() * t));
}

} // namespace

QString variantName(Variant v)
{
    switch (v) {
    case Variant::Light: return QStringLiteral("light");
    case Variant::Dark: return QStringLiteral("dark");
    case Variant::HighContrast: return QStringLiteral("high-contrast");
    }
    return {};
}

Palette fromTokens(const QByteArray &tokensJson, Variant variant, const QColor &brandPrimary)
{
    Palette p;
    const auto root = QJsonDocument::fromJson(tokensJson).object();
    const auto color = root.value(QStringLiteral("color")).toObject();
    const bool dark = variant == Variant::Dark;
    const auto g = color.value(dark ? QStringLiteral("dark") : QStringLiteral("light")).toObject();
    if (g.isEmpty())
        return p;
    p.background = token(g, "background", Qt::white);
    p.surface = token(g, "surface", p.background);
    p.surfaceRaised = token(g, "surfaceRaised", p.background);
    p.surfaceSunken = token(g, "surfaceSunken", p.surface);
    p.border = token(g, "border", Qt::gray);
    p.textPrimary = token(g, "textPrimary", Qt::black);
    p.textSecondary = token(g, "textSecondary", Qt::darkGray);
    p.textOnPrimary = token(g, "textOnPrimary", Qt::white);
    p.success = token(g, "success", Qt::darkGreen);
    p.warning = token(g, "warning", Qt::darkYellow);
    p.danger = token(g, "danger", Qt::darkRed);
    // The brand color, shifted in tone until it reaches 4.5:1 on this background (lighter on dark). The dark group's own
    // "primary" token is not used: it does not follow the brand (it is the blue of the first token draft).
    const auto primary = Contrast::ensure(brandPrimary, p.background, 4.5);
    if (!primary)
        return p;
    p.primary = *primary;
    p.info = dark ? p.primary : token(g, "info", p.primary);
    p.focus = p.primary;
    // Text on the primary: the token, or black/white, whichever reaches 4.5:1.
    if (Contrast::ratio(p.textOnPrimary, p.primary) < 4.5)
        p.textOnPrimary = Contrast::ratio(Qt::white, p.primary) >= Contrast::ratio(Qt::black, p.primary) ? QColor(Qt::white) : QColor(Qt::black);

    if (variant == Variant::HighContrast) {
        // Pure black on white, borders as strong as text, primary at 7:1 (WCAG AAA).
        p.background = Qt::white;
        p.surface = Qt::white;
        p.surfaceRaised = Qt::white;
        p.surfaceSunken = QColor(QStringLiteral("#EEF0F4"));
        p.textPrimary = Qt::black;
        p.textSecondary = QColor(QStringLiteral("#232933"));
        p.border = Qt::black;
        if (const auto strong = Contrast::ensure(p.primary, Qt::white, 7.0))
            p.primary = *strong;
        p.focus = p.primary;
        p.textOnPrimary = Qt::white;
    }
    p.valid = true;
    return p;
}

QString toKdeColorScheme(const Palette &p, const QString &name)
{
    const bool dark = Contrast::relativeLuminance(p.background) < 0.2;
    const QColor inactive = p.textSecondary;
    const QColor hover = mix(p.primary, p.background, 0.35);
    const QColor alternate = mix(p.surface, p.surfaceSunken, 0.5);
    const QColor visited = mix(p.primary, dark ? QColor(Qt::white) : QColor(Qt::black), 0.25);
    const QColor selectionBg = p.primary;
    const QColor selectionFg = p.textOnPrimary;

    auto group = [&](const QString &title, const QColor &bg, const QColor &alt, const QColor &fg) {
        QString s = QStringLiteral("[%1]\n").arg(title);
        s += QStringLiteral("BackgroundAlternate=%1\n").arg(rgb(alt));
        s += QStringLiteral("BackgroundNormal=%1\n").arg(rgb(bg));
        s += QStringLiteral("DecorationFocus=%1\n").arg(rgb(p.focus));
        s += QStringLiteral("DecorationHover=%1\n").arg(rgb(hover));
        s += QStringLiteral("ForegroundActive=%1\n").arg(rgb(p.primary));
        s += QStringLiteral("ForegroundInactive=%1\n").arg(rgb(title == QStringLiteral("Colors:Selection") ? selectionFg : inactive));
        s += QStringLiteral("ForegroundLink=%1\n").arg(rgb(title == QStringLiteral("Colors:Selection") ? selectionFg : p.primary));
        s += QStringLiteral("ForegroundNegative=%1\n").arg(rgb(p.danger));
        s += QStringLiteral("ForegroundNeutral=%1\n").arg(rgb(p.warning));
        s += QStringLiteral("ForegroundNormal=%1\n").arg(rgb(fg));
        s += QStringLiteral("ForegroundPositive=%1\n").arg(rgb(p.success));
        s += QStringLiteral("ForegroundVisited=%1\n\n").arg(rgb(title == QStringLiteral("Colors:Selection") ? selectionFg : visited));
        return s;
    };

    QString out;
    out += QStringLiteral("[ColorEffects:Disabled]\nColor=%1\nColorAmount=0\nColorEffect=0\nContrastAmount=0.65\nContrastEffect=1\n"
                          "IntensityAmount=0.1\nIntensityEffect=2\n\n")
               .arg(rgb(p.surface));
    out += QStringLiteral("[ColorEffects:Inactive]\nChangeSelectionColor=true\nColor=%1\nColorAmount=0.025\nColorEffect=2\n"
                          "ContrastAmount=0.1\nContrastEffect=2\nEnable=false\nIntensityAmount=0\nIntensityEffect=0\n\n")
               .arg(rgb(p.border));
    out += group(QStringLiteral("Colors:Button"), p.surfaceRaised, p.surface, p.textPrimary);
    out += group(QStringLiteral("Colors:Complementary"), dark ? p.surfaceSunken : QColor(QStringLiteral("#161A21")),
                 dark ? p.surface : QColor(QStringLiteral("#232933")), dark ? p.textPrimary : QColor(QStringLiteral("#EEF1F6")));
    out += group(QStringLiteral("Colors:Header"), p.surface, p.surfaceSunken, p.textPrimary);
    out += group(QStringLiteral("Colors:Header][Inactive"), p.surface, p.surfaceSunken, p.textPrimary);
    out += group(QStringLiteral("Colors:Selection"), selectionBg, mix(selectionBg, p.background, 0.2), selectionFg);
    out += group(QStringLiteral("Colors:Tooltip"), p.surfaceRaised, p.surface, p.textPrimary);
    out += group(QStringLiteral("Colors:View"), p.background, alternate, p.textPrimary);
    out += group(QStringLiteral("Colors:Window"), p.surface, p.surfaceSunken, p.textPrimary);
    out += QStringLiteral("[General]\nColorScheme=%1\nName=%1\nshadeSortColumn=true\n\n[KDE]\ncontrast=4\n\n").arg(name);
    out += QStringLiteral("[WM]\nactiveBackground=%1\nactiveBlend=%2\nactiveForeground=%2\ninactiveBackground=%1\n"
                          "inactiveBlend=%3\ninactiveForeground=%3\n")
               .arg(rgb(p.surface), rgb(p.textPrimary), rgb(inactive));
    return out;
}

} // namespace Exp::ColorScheme
