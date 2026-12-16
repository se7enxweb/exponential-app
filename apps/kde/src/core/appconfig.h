// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QColor>
#include <QList>
#include <QString>
#include <QStringList>

namespace Exp {

/** A site of the configuration or one the user added (docs/spec.md, section 7). */
struct SiteEntry {
    QString id;
    QString name;
    QString baseUrl;      // https://host[/path], without trailing slash
    QString siteaccess;   // empty = chosen by the base URL
    QString clientId;     // OAuth public client id
    bool loopbackRedirect = false; // http://127.0.0.1:47913/oauth/callback instead of the custom scheme
    bool fromConfig = false;

    bool operator==(const SiteEntry &o) const = default;
};

/**
 * The white-label configuration (config/app.config.json, docs/spec.md section 14). Unknown keys are ignored with a
 * warning, missing keys take the defaults of the spec.
 */
struct AppConfig {
    // app
    QString name = QStringLiteral("Exponential");
    QString shortName = QStringLiteral("Exponential");
    QString bundleId = QStringLiteral("earth.exponential.app");
    QString urlScheme = QStringLiteral("earth.exponential.app");
    QString webOrigin = QStringLiteral("https://app.exponential.earth");
    QString supportUrl = QStringLiteral("https://exponential.earth/support");
    QString privacyUrl = QStringLiteral("https://exponential.earth/privacy");
    QString sourceUrl = QStringLiteral("https://github.com/se7enxweb/exponential-app");
    QString copyrightHolder = QStringLiteral("Exponential Foundation and 7x");
    int copyrightStartYear = 1998;
    // support (S2 About)
    QString forumUrl = QStringLiteral("https://share.exponential.earth");
    QString wikiUrl = QStringLiteral("https://ezpedia.exponential.earth");
    QString issuesUrl = QStringLiteral("https://github.com/se7enxweb/exponential-app/issues");
    QString commercialUrl = QStringLiteral("https://se7enx.com");
    QString websiteUrl = QStringLiteral("https://exponential.earth");
    QString docsUrl = QStringLiteral("https://doc.exponential.earth");
    QString headlessGuideUrl = QStringLiteral("https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md");
    QString oauthGuideUrl = QStringLiteral("https://github.com/se7enxweb/exponential/blob/main/doc/eng-us/headless/oauth-for-apps.md");
    QString flutterWebUrl = QStringLiteral("https://se7enxweb.github.io/exponential-app/");
    QString webAppUrl = QStringLiteral("https://se7enxweb.github.io/exponential-app/web/");
    QString webAppAboutUrl = QStringLiteral("https://se7enxweb.github.io/exponential-app/web/about");
    // brand
    QColor primary = QColor(QStringLiteral("#F15A28"));
    QColor secondary = QColor(QStringLiteral("#1F5FD6"));
    QString fontFamily;
    // sites
    QString defaultSite = QStringLiteral("demo");
    bool allowUserSites = true;
    QList<SiteEntry> sites;
    // modes
    bool readerMode = true;
    bool editorMode = true;
    bool adminMode = true;
    // features
    bool offline = true;
    bool bookmarks = true;
    bool share = true;
    bool requireAltText = true;
    // media
    int defaultParentLocationId = 0;
    QString imageAlias = QStringLiteral("large");
    QString thumbnailAlias = QStringLiteral("small");
    // locales
    QStringList locales = {QStringLiteral("en"), QStringLiteral("de")};
    QString defaultLocale = QStringLiteral("en");

    /** Parses a configuration; returns the defaults where the document has no value. */
    static AppConfig fromJson(const QByteArray &json, QStringList *warnings = nullptr, QString *error = nullptr);
    /** The configuration built into the application (resource :/config/app.config.json). */
    static const AppConfig &builtIn();

    /** The redirect URI of the custom scheme: {urlScheme}:/oauth/callback */
    QString schemeRedirectUri() const { return urlScheme + QStringLiteral(":/oauth/callback"); }
    static constexpr quint16 LoopbackPort = 47913;
    static QString loopbackRedirectUri() { return QStringLiteral("http://127.0.0.1:47913/oauth/callback"); }
};

/** Normalizes a base URL a user typed: adds https://, removes trailing slashes and an /api/... suffix. */
QString normalizeBaseUrl(const QString &input, bool allowHttp = false);

/** A site id (slug) from a host name: "www.example.com" -> "www-example-com". */
QString siteIdFromUrl(const QString &baseUrl);

} // namespace Exp
