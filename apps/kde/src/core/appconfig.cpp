// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "appconfig.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSet>
#include <QUrl>

namespace Exp {

namespace {

void warnUnknown(const QJsonObject &o, const QSet<QString> &known, const QString &where, QStringList *warnings)
{
    if (!warnings)
        return;
    for (auto it = o.begin(); it != o.end(); ++it) {
        if (!known.contains(it.key()))
            warnings->append(QStringLiteral("unknown key %1%2 ignored").arg(where, it.key()));
    }
}

QString str(const QJsonObject &o, const char *key, const QString &fallback)
{
    const auto v = o.value(QLatin1String(key));
    return v.isString() ? v.toString() : fallback;
}

bool boolean(const QJsonObject &o, const char *key, bool fallback)
{
    const auto v = o.value(QLatin1String(key));
    return v.isBool() ? v.toBool() : fallback;
}

QColor color(const QJsonObject &o, const char *key, const QColor &fallback, QStringList *warnings)
{
    const auto v = o.value(QLatin1String(key));
    if (!v.isString())
        return fallback;
    static const QRegularExpression hex(QStringLiteral("^#[0-9A-Fa-f]{6}$"));
    if (!hex.match(v.toString()).hasMatch()) {
        if (warnings)
            warnings->append(QStringLiteral("brand.%1 is not #RRGGBB, default used").arg(QLatin1String(key)));
        return fallback;
    }
    return QColor(v.toString());
}

} // namespace

AppConfig AppConfig::fromJson(const QByteArray &json, QStringList *warnings, QString *error)
{
    AppConfig c;
    QJsonParseError pe;
    const auto doc = QJsonDocument::fromJson(json, &pe);
    if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
        if (error)
            *error = pe.error != QJsonParseError::NoError ? pe.errorString() : QStringLiteral("not a JSON object");
        return c;
    }
    const auto root = doc.object();
    warnUnknown(root, {QStringLiteral("$schema"), QStringLiteral("app"), QStringLiteral("brand"), QStringLiteral("sites"),
                       QStringLiteral("support"), QStringLiteral("apple"),
                       QStringLiteral("modes"), QStringLiteral("features"), QStringLiteral("media"),
                       QStringLiteral("locales"), QStringLiteral("defaultLocale")},
                QString(), warnings);

    const auto app = root.value(QStringLiteral("app")).toObject();
    warnUnknown(app, {QStringLiteral("name"), QStringLiteral("shortName"), QStringLiteral("bundleId"), QStringLiteral("urlScheme"),
                      QStringLiteral("webOrigin"), QStringLiteral("supportUrl"), QStringLiteral("privacyUrl"),
                      QStringLiteral("sourceUrl"), QStringLiteral("copyrightHolder"), QStringLiteral("copyrightStartYear")},
                QStringLiteral("app."), warnings);
    c.name = str(app, "name", c.name);
    c.shortName = str(app, "shortName", c.name.size() <= 12 ? c.name : c.shortName);
    c.bundleId = str(app, "bundleId", c.bundleId);
    c.urlScheme = str(app, "urlScheme", c.bundleId);
    c.webOrigin = str(app, "webOrigin", c.webOrigin);
    c.supportUrl = str(app, "supportUrl", c.supportUrl);
    c.privacyUrl = str(app, "privacyUrl", c.privacyUrl);
    c.sourceUrl = str(app, "sourceUrl", c.sourceUrl);
    c.copyrightHolder = str(app, "copyrightHolder", c.copyrightHolder);
    c.copyrightStartYear = app.value(QStringLiteral("copyrightStartYear")).toInt(c.copyrightStartYear);

    const auto support = root.value(QStringLiteral("support")).toObject();
    warnUnknown(support, {QStringLiteral("forumUrl"), QStringLiteral("wikiUrl"), QStringLiteral("issuesUrl"), QStringLiteral("commercialUrl"),
                          QStringLiteral("websiteUrl"), QStringLiteral("docsUrl"), QStringLiteral("headlessGuideUrl"),
                          QStringLiteral("oauthGuideUrl"), QStringLiteral("flutterWebUrl"), QStringLiteral("webAppUrl"),
                          QStringLiteral("webAppAboutUrl")},
                QStringLiteral("support."), warnings);
    c.forumUrl = str(support, "forumUrl", c.forumUrl);
    c.wikiUrl = str(support, "wikiUrl", c.wikiUrl);
    c.issuesUrl = str(support, "issuesUrl", c.issuesUrl);
    c.commercialUrl = str(support, "commercialUrl", c.commercialUrl);
    c.websiteUrl = str(support, "websiteUrl", c.websiteUrl);
    c.docsUrl = str(support, "docsUrl", c.docsUrl);
    c.headlessGuideUrl = str(support, "headlessGuideUrl", c.headlessGuideUrl);
    c.oauthGuideUrl = str(support, "oauthGuideUrl", c.oauthGuideUrl);
    c.flutterWebUrl = str(support, "flutterWebUrl", c.flutterWebUrl);
    c.webAppUrl = str(support, "webAppUrl", c.webAppUrl);
    c.webAppAboutUrl = str(support, "webAppAboutUrl", c.webAppAboutUrl);

    const auto brand = root.value(QStringLiteral("brand")).toObject();
    warnUnknown(brand, {QStringLiteral("primary"), QStringLiteral("secondary"), QStringLiteral("logo"), QStringLiteral("logoDark"),
                        QStringLiteral("appIcon"), QStringLiteral("fontFamily")},
                QStringLiteral("brand."), warnings);
    c.primary = color(brand, "primary", c.primary, warnings);
    c.secondary = color(brand, "secondary", c.secondary, warnings);
    c.fontFamily = str(brand, "fontFamily", QString());

    const auto sites = root.value(QStringLiteral("sites")).toObject();
    warnUnknown(sites, {QStringLiteral("default"), QStringLiteral("allowUserSites"), QStringLiteral("list")},
                QStringLiteral("sites."), warnings);
    c.allowUserSites = boolean(sites, "allowUserSites", c.allowUserSites);
    const auto list = sites.value(QStringLiteral("list"));
    if (list.isArray()) {
        static const QRegularExpression idPattern(QStringLiteral("^[a-z0-9][a-z0-9_-]*$"));
        for (const auto &v : list.toArray()) {
            const auto s = v.toObject();
            SiteEntry e;
            e.id = s.value(QStringLiteral("id")).toString();
            e.name = s.value(QStringLiteral("name")).toString();
            e.baseUrl = normalizeBaseUrl(s.value(QStringLiteral("baseUrl")).toString());
            e.siteaccess = s.value(QStringLiteral("siteaccess")).toString();
            e.clientId = s.value(QStringLiteral("oauth")).toObject().value(QStringLiteral("clientId")).toString(QStringLiteral("exponential-app"));
            e.fromConfig = true;
            if (!idPattern.match(e.id).hasMatch() || e.name.isEmpty() || e.baseUrl.isEmpty()) {
                if (warnings)
                    warnings->append(QStringLiteral("sites.list entry \"%1\" is incomplete or not https, ignored").arg(e.id));
                continue;
            }
            c.sites.append(e);
        }
    } else {
        SiteEntry demo;
        demo.id = QStringLiteral("demo");
        demo.name = QStringLiteral("Exponential Demo");
        demo.baseUrl = QStringLiteral("https://demo.exponential.earth");
        demo.clientId = QStringLiteral("exponential-app");
        demo.fromConfig = true;
        c.sites.append(demo);
    }
    const auto def = sites.value(QStringLiteral("default"));
    c.defaultSite = def.isString() ? def.toString() : (c.sites.isEmpty() ? QString() : c.sites.first().id);

    const auto modes = root.value(QStringLiteral("modes")).toObject();
    warnUnknown(modes, {QStringLiteral("reader"), QStringLiteral("editor"), QStringLiteral("admin")}, QStringLiteral("modes."), warnings);
    c.readerMode = boolean(modes, "reader", c.readerMode);
    c.editorMode = boolean(modes, "editor", c.editorMode);
    c.adminMode = boolean(modes, "admin", c.adminMode);

    const auto features = root.value(QStringLiteral("features")).toObject();
    warnUnknown(features, {QStringLiteral("offline"), QStringLiteral("bookmarks"), QStringLiteral("share"), QStringLiteral("requireAltText")},
                QStringLiteral("features."), warnings);
    c.offline = boolean(features, "offline", c.offline);
    c.bookmarks = boolean(features, "bookmarks", c.bookmarks);
    c.share = boolean(features, "share", c.share);
    c.requireAltText = boolean(features, "requireAltText", c.requireAltText);

    const auto media = root.value(QStringLiteral("media")).toObject();
    warnUnknown(media, {QStringLiteral("defaultParentLocationId"), QStringLiteral("imageAlias"), QStringLiteral("thumbnailAlias")},
                QStringLiteral("media."), warnings);
    c.defaultParentLocationId = media.value(QStringLiteral("defaultParentLocationId")).toInt(0);
    c.imageAlias = str(media, "imageAlias", c.imageAlias);
    c.thumbnailAlias = str(media, "thumbnailAlias", c.thumbnailAlias);

    const auto locales = root.value(QStringLiteral("locales"));
    if (locales.isArray() && !locales.toArray().isEmpty()) {
        c.locales.clear();
        for (const auto &l : locales.toArray())
            c.locales.append(l.toString());
    }
    c.defaultLocale = str(root, "defaultLocale", c.locales.value(0, c.defaultLocale));
    return c;
}

const AppConfig &AppConfig::builtIn()
{
    static const AppConfig config = [] {
        QFile f(QStringLiteral(":/config/app.config.json"));
        if (!f.open(QIODevice::ReadOnly))
            return AppConfig{};
        QStringList warnings;
        auto c = AppConfig::fromJson(f.readAll(), &warnings);
        for (const auto &w : std::as_const(warnings))
            qWarning("app.config.json: %s", qPrintable(w));
        return c;
    }();
    return config;
}

QString normalizeBaseUrl(const QString &input, bool allowHttp)
{
    QString s = input.trimmed();
    if (s.isEmpty())
        return {};
    if (!s.contains(QStringLiteral("://")))
        s.prepend(QStringLiteral("https://"));
    QUrl url(s, QUrl::StrictMode);
    if (!url.isValid() || url.host().isEmpty())
        return {};
    const auto scheme = url.scheme().toLower();
    if (scheme != QStringLiteral("https") && !(allowHttp && scheme == QStringLiteral("http")))
        return {};
    url.setQuery(QString());
    url.setFragment(QString());
    QString path = url.path();
    static const QRegularExpression apiSuffix(QStringLiteral("/api(/.*)?$"));
    path.remove(apiSuffix);
    while (path.endsWith(QLatin1Char('/')))
        path.chop(1);
    url.setPath(path);
    url.setHost(url.host().toLower());
    return url.toString(QUrl::FullyEncoded);
}

QString siteIdFromUrl(const QString &baseUrl)
{
    const QUrl url(baseUrl);
    QString id = (url.host() + url.path()).toLower();
    static const QRegularExpression bad(QStringLiteral("[^a-z0-9]+"));
    id.replace(bad, QStringLiteral("-"));
    while (id.startsWith(QLatin1Char('-')))
        id.remove(0, 1);
    while (id.endsWith(QLatin1Char('-')))
        id.chop(1);
    return id.isEmpty() ? QStringLiteral("site") : id;
}

} // namespace Exp
