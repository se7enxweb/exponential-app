// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "appcontext.h"
#include "core/colorscheme.h"
#include "core/contrast.h"
#include "core/routes.h"

#include "expapp-version.h"

#include <KColorScheme>
#include <KConfigGroup>
#include <QFont>
#include <KLocalizedString>
#include <KSharedConfig>
#include <QClipboard>
#include <QDesktopServices>
#include <QDir>
#include <QDate>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QGuiApplication>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>
#include <QStyleHints>
#include <QUrlQuery>

namespace Exp {

AppContext::AppContext(const AppConfig &config, const QString &appId, QObject *parent)
    : QObject(parent)
    , m_config(config)
    , m_appId(appId)
{
    QSettings s;
    m_appearance = s.value(QStringLiteral("Appearance/Mode"), QStringLiteral("system")).toString();
    m_textScale = s.value(QStringLiteral("Appearance/TextScale"), 0.0).toDouble();
    m_uiLanguage = s.value(QStringLiteral("Appearance/Language")).toString();
    m_startLanguage = m_uiLanguage;
    m_systemPointSize = QGuiApplication::font().pointSizeF();
    connect(QGuiApplication::styleHints(), &QStyleHints::colorSchemeChanged, this, [this] {
        if (m_appearance == QStringLiteral("system"))
            applyAppearance();
    });
    applyAppearance();
    if (m_textScale > 0)
        setTextScale(m_textScale);
}

QString AppContext::version() const
{
    return QStringLiteral(EXPAPP_VERSION_STRING);
}

QVariantMap AppContext::buildInfo() const
{
    QFile f(QStringLiteral(":/build/build_info.json"));
    if (!f.open(QIODevice::ReadOnly))
        return {{QStringLiteral("version"), version()}};
    return QJsonDocument::fromJson(f.readAll()).object().toVariantMap();
}

QString AppContext::copyright() const
{
    const auto info = buildInfo();
    const int year = QDateTime::fromString(info.value(QStringLiteral("buildDate")).toString(), Qt::ISODate).date().year();
    return QStringLiteral("Copyright (C) %1 - %2 %3 and contributors")
        .arg(m_config.copyrightStartYear)
        .arg(year > 2000 ? year : QDate::currentDate().year())
        .arg(m_config.copyrightHolder);
}

QVariantMap AppContext::support() const
{
    return {{QStringLiteral("forumUrl"), m_config.forumUrl},         {QStringLiteral("wikiUrl"), m_config.wikiUrl},
            {QStringLiteral("issuesUrl"), m_config.issuesUrl},       {QStringLiteral("commercialUrl"), m_config.commercialUrl},
            {QStringLiteral("websiteUrl"), m_config.websiteUrl},     {QStringLiteral("docsUrl"), m_config.docsUrl},
            {QStringLiteral("sourceUrl"), m_config.sourceUrl},       {QStringLiteral("privacyUrl"), m_config.privacyUrl},
            {QStringLiteral("headlessGuideUrl"), m_config.headlessGuideUrl}, {QStringLiteral("oauthGuideUrl"), m_config.oauthGuideUrl},
            {QStringLiteral("flutterWebUrl"), m_config.flutterWebUrl}, {QStringLiteral("webAppUrl"), m_config.webAppUrl},
            {QStringLiteral("webAppAboutUrl"), m_config.webAppAboutUrl}};
}

QString AppContext::licenseText() const
{
    QFile f(QStringLiteral(":/legal/LICENSE.txt"));
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
}

QString AppContext::versionSummary() const
{
    const auto info = buildInfo();
    const auto tag = info.value(QStringLiteral("tag")).toString();
    QStringList branch{info.value(QStringLiteral("line")).toString()};
    if (!info.value(QStringLiteral("branch")).toString().isEmpty())
        branch << info.value(QStringLiteral("branch")).toString();
    if (!info.value(QStringLiteral("commit")).toString().isEmpty())
        branch << info.value(QStringLiteral("commit")).toString();
    return QStringList{i18nc("@info about", "Version %1", info.value(QStringLiteral("version")).toString()),
                       i18nc("@info about", "Branch version %1", branch.join(QStringLiteral(" · "))),
                       tag.isEmpty() ? i18nc("@info about", "Release: development build") : i18nc("@info about", "Release %1", tag),
                       i18nc("@info about", "Release date %1", QLocale().toString(QDate::fromString(info.value(QStringLiteral("released")).toString(), Qt::ISODate), QLocale::ShortFormat))}
        .join(QLatin1Char('\n'));
}

bool AppContext::reduceMotion() const
{
    // Plasma's animation speed 0 (kdeglobals AnimationDurationFactor) is honoured by Kirigami.Units already.
    return KSharedConfig::openConfig()->group(QStringLiteral("KDE")).readEntry("AnimationDurationFactor", 1.0) <= 0.0;
}

void AppContext::applyStoredLanguage()
{
    const auto lang = QSettings().value(QStringLiteral("Appearance/Language")).toString();
    if (!lang.isEmpty())
        KLocalizedString::setLanguages({lang});
}

QString AppContext::schemePath(const QString &variant)
{
    // Generated at start from the built-in tokens and brand, so a white-label build needs no extra files.
    const auto dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/color-schemes");
    QDir().mkpath(dir);
    const auto path = dir + QStringLiteral("/%1.colors").arg(variant);
    QFile tokens(QStringLiteral(":/design/tokens.json"));
    tokens.open(QIODevice::ReadOnly);
    const auto json = tokens.readAll();
    const auto v = variant == QStringLiteral("dark") ? ColorScheme::Variant::Dark
        : variant == QStringLiteral("high-contrast") ? ColorScheme::Variant::HighContrast
                                                     : ColorScheme::Variant::Light;
    const auto palette = ColorScheme::fromTokens(json, v, m_config.primary);
    const auto title = variant == QStringLiteral("dark") ? i18nc("@item color scheme", "%1 Dark", m_config.name)
        : variant == QStringLiteral("high-contrast")      ? i18nc("@item color scheme", "%1 High Contrast", m_config.name)
                                                          : i18nc("@item color scheme", "%1 Light", m_config.name);
    QSaveFile f(path);
    if (palette.valid && f.open(QIODevice::WriteOnly)) {
        f.write(ColorScheme::toKdeColorScheme(palette, title).toUtf8());
        f.commit();
    }
    if (palette.valid) {
        m_brand = palette.primary;
        m_onBrand = palette.textOnPrimary;
    }
    return path;
}

void AppContext::applyAppearance()
{
    QString variant;
    if (m_appearance == QStringLiteral("light"))
        variant = QStringLiteral("light");
    else if (m_appearance == QStringLiteral("dark"))
        variant = QStringLiteral("dark");
    else if (m_appearance == QStringLiteral("highContrast"))
        variant = QStringLiteral("high-contrast");

    if (variant.isEmpty()) {
        // System: Plasma's own color scheme; the brand color is used for accents only, adjusted to the window.
        qApp->setProperty("KDE_COLOR_SCHEME_PATH", QVariant());
        qApp->setPalette(KColorScheme::createApplicationPalette(KSharedConfig::openConfig()));
        const auto window = qApp->palette().color(QPalette::Window);
        m_dark = Contrast::relativeLuminance(window) < 0.2;
        schemePath(m_dark ? QStringLiteral("dark") : QStringLiteral("light")); // computes the brand color
    } else {
        const auto path = schemePath(variant);
        qApp->setProperty("KDE_COLOR_SCHEME_PATH", path);
        qApp->setPalette(KColorScheme::createApplicationPalette(KSharedConfig::openConfig(path, KConfig::SimpleConfig)));
        m_dark = variant == QStringLiteral("dark");
    }
    Q_EMIT appearanceChanged();
}

void AppContext::setAppearance(const QString &a)
{
    if (a == m_appearance)
        return;
    m_appearance = a;
    QSettings().setValue(QStringLiteral("Appearance/Mode"), a);
    applyAppearance();
}

void AppContext::setTextScale(double s)
{
    const double scale = s <= 0 ? 0 : qBound(0.85, s, 2.0);
    m_textScale = scale;
    QSettings().setValue(QStringLiteral("Appearance/TextScale"), scale);
    auto font = QGuiApplication::font();
    font.setPointSizeF(m_systemPointSize * (scale > 0 ? scale : 1.0));
    QGuiApplication::setFont(font);
    Q_EMIT textScaleChanged();
}

void AppContext::setUiLanguage(const QString &l)
{
    if (l == m_uiLanguage)
        return;
    m_uiLanguage = l;
    QSettings().setValue(QStringLiteral("Appearance/Language"), l);
    Q_EMIT uiLanguageChanged();
}

QString AppContext::errorTitle(const QVariantMap &error) const
{
    const auto kind = error.value(QStringLiteral("kind")).toString();
    if (kind == QStringLiteral("network"))
        return i18nc("@title error", "No connection");
    if (kind == QStringLiteral("forbidden"))
        return i18nc("@title error", "No permission");
    if (kind == QStringLiteral("notFound"))
        return i18nc("@title error", "Not found");
    if (kind == QStringLiteral("disabled"))
        return i18nc("@title error", "Switched off on this site");
    if (kind == QStringLiteral("server"))
        return i18nc("@title error", "The site had a problem");
    if (kind == QStringLiteral("unauthorized"))
        return i18nc("@title error", "Signed out");
    return i18nc("@title error", "Something went wrong");
}

QString AppContext::errorMessage(const QVariantMap &error) const
{
    const auto kind = error.value(QStringLiteral("kind")).toString();
    if (kind == QStringLiteral("network"))
        return i18nc("@info", "The site cannot be reached. Check your connection and try again.");
    if (kind == QStringLiteral("unauthorized"))
        return i18nc("@info", "Your sign-in has expired. Please sign in again.");
    if (kind == QStringLiteral("forbidden"))
        return i18nc("@info", "You don't have permission to do this.");
    if (kind == QStringLiteral("notFound"))
        return i18nc("@info", "Not found, or not visible to you.");
    if (kind == QStringLiteral("rateLimited")) {
        const int s = error.value(QStringLiteral("retryAfter")).toInt();
        return s > 0 ? i18ncp("@info", "Too many requests. Please wait %1 second.", "Too many requests. Please wait %1 seconds.", s)
                     : i18nc("@info", "Too many requests. Please wait a moment.");
    }
    if (kind == QStringLiteral("badInput")) {
        const auto detail = error.value(QStringLiteral("detail")).toString();
        return detail.isEmpty() ? i18nc("@info", "The site did not accept the values.")
                                : i18nc("@info %1 is the server's message", "The site did not accept the values: %1", detail);
    }
    if (kind == QStringLiteral("conflict"))
        return i18nc("@info", "Someone published a newer version.");
    if (kind == QStringLiteral("disabled"))
        return i18nc("@info", "This feature is switched off on this site. The site administrator can switch it on.");
    if (kind == QStringLiteral("server")) {
        const auto id = error.value(QStringLiteral("requestId")).toString();
        return id.isEmpty() ? i18nc("@info", "The site had a problem. Please try again later.")
                            : i18nc("@info %1 is a request id", "The site had a problem. Request ID: %1", id);
    }
    const auto detail = error.value(QStringLiteral("detail")).toString();
    return detail.isEmpty() ? i18nc("@info", "Something went wrong.") : detail;
}

QString AppContext::signInFailedMessage(const QString &kind, const QString &detail) const
{
    if (kind == QStringLiteral("denied"))
        return i18nc("@info", "The site did not allow the sign-in. Your account may need the permission to authorize apps.");
    if (kind == QStringLiteral("stateMismatch"))
        return i18nc("@info", "The sign-in answer did not match the request and was ignored. Please try again.");
    if (kind == QStringLiteral("browserFailed"))
        return i18nc("@info", "The web browser could not be opened.");
    if (kind == QStringLiteral("storeFailed"))
        return i18nc("@info", "The sign-in could not be stored in the system wallet. You stay signed in until the app closes.");
    if (kind == QStringLiteral("revoked"))
        return i18nc("@info", "Your sign-in was used twice and the site ended it for safety. Please sign in again.");
    if (kind == QStringLiteral("loopbackBusy"))
        return i18nc("@info %1 is a port number", "Port %1 is in use by another program, so the sign-in cannot return to the app.", detail);
    return detail.isEmpty() ? i18nc("@info", "The sign-in failed.") : i18nc("@info %1 is the server's reason", "The sign-in failed: %1", detail);
}

QString AppContext::siteCheckMessage(const QString &problem) const
{
    if (problem == QStringLiteral("invalidUrl"))
        return i18nc("@info", "Enter the address of the site, starting with https://.");
    if (problem == QStringLiteral("unreachable"))
        return i18nc("@info", "The site cannot be reached.");
    if (problem == QStringLiteral("notExponential"))
        return i18nc("@info", "This does not look like an Exponential site.");
    if (problem == QStringLiteral("disabled"))
        return i18nc("@info", "The content API is switched off on this site.");
    if (problem == QStringLiteral("tooOld"))
        return i18nc("@info", "This site runs an Exponential version that is too old. Version 6.0.15 or later is needed.");
    if (problem == QStringLiteral("duplicate"))
        return i18nc("@info", "This site is already in your list.");
    return i18nc("@info", "The site could not be checked.");
}

QString AppContext::validationMessage(const QString &code) const
{
    if (code == QStringLiteral("required"))
        return i18nc("@info field validation", "This field is required.");
    if (code == QStringLiteral("number"))
        return i18nc("@info field validation", "Enter a number.");
    if (code == QStringLiteral("email"))
        return i18nc("@info field validation", "Enter a valid email address.");
    if (code == QStringLiteral("url"))
        return i18nc("@info field validation", "Enter a full address, such as https://example.com.");
    if (code == QStringLiteral("server"))
        return i18nc("@info field validation", "The site did not accept this value.");
    return code; // the server's own message
}

void AppContext::copyToClipboard(const QString &text) const
{
    QGuiApplication::clipboard()->setText(text);
}

bool AppContext::openExternal(const QString &url) const
{
    const QUrl u(url);
    const auto scheme = u.scheme().toLower();
    if (scheme != QStringLiteral("https") && scheme != QStringLiteral("http") && scheme != QStringLiteral("mailto"))
        return false;
    return QDesktopServices::openUrl(u);
}

void AppContext::mailLink(const QString &title, const QString &url) const
{
    QUrl mail(QStringLiteral("mailto:"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("subject"), title);
    q.addQueryItem(QStringLiteral("body"), url);
    mail.setQuery(q);
    QDesktopServices::openUrl(mail);
}

QVariantMap AppContext::parseRoute(const QString &route) const
{
    return Route::parse(route, m_config.urlScheme).toVariant();
}

void AppContext::openUrl(const QUrl &url)
{
    if (url.isEmpty())
        return;
    if (oauthHandler && url.path().endsWith(QStringLiteral("/oauth/callback")) && oauthHandler(url))
        return;
    const auto route = Route::parse(url, url.scheme() == m_config.urlScheme ? m_config.urlScheme : QString());
    if (route.isValid() && route.screen != QStringLiteral("oauth"))
        Q_EMIT navigate(route.toVariant());
}

} // namespace Exp
