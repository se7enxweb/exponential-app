// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
//
// exp-brand-check <app.config.json> <tokens.json>: fails the build when the brand primary of a white-label
// configuration cannot be made accessible (4.5:1 against the light and the dark background, docs/spec.md 11 and 14).

#include "core/appconfig.h"
#include "core/colorscheme.h"
#include "core/contrast.h"

#include <QCoreApplication>
#include <QFile>
#include <cstdio>

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    if (argc != 3) {
        std::fprintf(stderr, "usage: exp-brand-check <app.config.json> <tokens.json>\n");
        return 2;
    }
    QFile configFile(QString::fromLocal8Bit(argv[1])), tokensFile(QString::fromLocal8Bit(argv[2]));
    if (!configFile.open(QIODevice::ReadOnly) || !tokensFile.open(QIODevice::ReadOnly)) {
        std::fprintf(stderr, "exp-brand-check: cannot read the configuration or the tokens\n");
        return 2;
    }
    QStringList warnings;
    QString error;
    const auto config = Exp::AppConfig::fromJson(configFile.readAll(), &warnings, &error);
    if (!error.isEmpty()) {
        std::fprintf(stderr, "exp-brand-check: app.config.json: %s\n", qPrintable(error));
        return 1;
    }
    for (const auto &w : std::as_const(warnings))
        std::fprintf(stderr, "exp-brand-check: warning: %s\n", qPrintable(w));
    const auto tokens = tokensFile.readAll();
    int failures = 0;
    for (auto v : {Exp::ColorScheme::Variant::Light, Exp::ColorScheme::Variant::Dark, Exp::ColorScheme::Variant::HighContrast}) {
        const auto p = Exp::ColorScheme::fromTokens(tokens, v, config.primary);
        if (!p.valid) {
            std::fprintf(stderr, "exp-brand-check: brand.primary %s cannot be made accessible on the %s background\n",
                         qPrintable(config.primary.name()), qPrintable(Exp::ColorScheme::variantName(v)));
            ++failures;
            continue;
        }
        std::printf("brand %s: primary %s (%.2f:1), text on primary %.2f:1\n", qPrintable(Exp::ColorScheme::variantName(v)),
                    qPrintable(p.primary.name()), Exp::Contrast::ratio(p.primary, p.background),
                    Exp::Contrast::ratio(p.textOnPrimary, p.primary));
    }
    return failures ? 1 : 0;
}
