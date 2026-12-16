// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include "core/appconfig.h"

#include <QColor>
#include <QObject>
#include <QUrl>
#include <QVariantMap>

namespace Exp {

/**
 * The app as QML sees it ("App"): the white-label brand (docs/spec.md 14), appearance (system, light, dark, high
 * contrast through generated KDE color schemes of design/tokens.json), text size, language, routes of deep links and
 * the wording of errors (spec 15).
 */
class AppContext : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString name READ name CONSTANT)
    Q_PROPERTY(QString shortName READ shortName CONSTANT)
    Q_PROPERTY(QString appId READ appId CONSTANT)
    Q_PROPERTY(QString version READ version CONSTANT)
    Q_PROPERTY(QString urlScheme READ urlScheme CONSTANT)
    Q_PROPERTY(QString supportUrl READ supportUrl CONSTANT)
    Q_PROPERTY(QString privacyUrl READ privacyUrl CONSTANT)
    Q_PROPERTY(QString sourceUrl READ sourceUrl CONSTANT)
    Q_PROPERTY(QColor brandColor READ brandColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor onBrandColor READ onBrandColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor secondaryColor READ secondaryColor CONSTANT)
    Q_PROPERTY(bool readerMode READ readerMode CONSTANT)
    Q_PROPERTY(bool editorMode READ editorMode CONSTANT)
    Q_PROPERTY(bool adminMode READ adminMode CONSTANT)
    Q_PROPERTY(bool offlineFeature READ offlineFeature CONSTANT)
    Q_PROPERTY(bool bookmarksFeature READ bookmarksFeature CONSTANT)
    Q_PROPERTY(bool shareFeature READ shareFeature CONSTANT)
    Q_PROPERTY(bool requireAltText READ requireAltText CONSTANT)
    Q_PROPERTY(int defaultMediaFolder READ defaultMediaFolder CONSTANT)
    Q_PROPERTY(QString appearance READ appearance WRITE setAppearance NOTIFY appearanceChanged) // system|light|dark|highContrast
    Q_PROPERTY(bool darkActive READ darkActive NOTIFY appearanceChanged)
    Q_PROPERTY(double textScale READ textScale WRITE setTextScale NOTIFY textScaleChanged)     // 0 = follow the system, else 0.85..2.0
    Q_PROPERTY(QString uiLanguage READ uiLanguage WRITE setUiLanguage NOTIFY uiLanguageChanged) // "" = system, en, de
    Q_PROPERTY(QStringList uiLanguages READ uiLanguages CONSTANT)
    Q_PROPERTY(bool languageChangePending READ languageChangePending NOTIFY uiLanguageChanged)
    Q_PROPERTY(bool reduceMotion READ reduceMotion CONSTANT)
    // S2 About
    Q_PROPERTY(QVariantMap buildInfo READ buildInfo CONSTANT)
    Q_PROPERTY(QString copyright READ copyright CONSTANT)
    Q_PROPERTY(QVariantMap support READ support CONSTANT)
    Q_PROPERTY(QString licenseText READ licenseText CONSTANT)
    Q_PROPERTY(QString versionSummary READ versionSummary CONSTANT)

public:
    AppContext(const AppConfig &config, const QString &appId, QObject *parent = nullptr);

    QString name() const { return m_config.name; }
    QString shortName() const { return m_config.shortName; }
    QString appId() const { return m_appId; }
    QString version() const;
    QString urlScheme() const { return m_config.urlScheme; }
    QString supportUrl() const { return m_config.supportUrl; }
    QString privacyUrl() const { return m_config.privacyUrl; }
    QString sourceUrl() const { return m_config.sourceUrl; }
    QColor brandColor() const { return m_brand; }
    QColor onBrandColor() const { return m_onBrand; }
    QColor secondaryColor() const { return m_config.secondary; }
    bool readerMode() const { return m_config.readerMode; }
    bool editorMode() const { return m_config.editorMode; }
    bool adminMode() const { return m_config.adminMode; }
    bool offlineFeature() const { return m_config.offline; }
    bool bookmarksFeature() const { return m_config.bookmarks; }
    bool shareFeature() const { return m_config.share; }
    bool requireAltText() const { return m_config.requireAltText; }
    int defaultMediaFolder() const { return m_config.defaultParentLocationId; }

    QString appearance() const { return m_appearance; }
    void setAppearance(const QString &a);
    bool darkActive() const { return m_dark; }
    double textScale() const { return m_textScale; }
    void setTextScale(double s);
    QString uiLanguage() const { return m_uiLanguage; }
    void setUiLanguage(const QString &l);
    QStringList uiLanguages() const { return m_config.locales; }
    bool languageChangePending() const { return m_uiLanguage != m_startLanguage; }
    bool reduceMotion() const;
    QVariantMap buildInfo() const;
    QString copyright() const;
    QVariantMap support() const;
    QString licenseText() const;
    /** The version block of S2 as lines (copied by "Copy"). */
    QString versionSummary() const;

    /** Applies the stored language before the first i18n() call. */
    static void applyStoredLanguage();
    void applyAppearance();

    /** The sentence for an error (ApiError::toVariant()), spec 15. */
    Q_INVOKABLE QString errorMessage(const QVariantMap &error) const;
    Q_INVOKABLE QString errorTitle(const QVariantMap &error) const;
    Q_INVOKABLE QString signInFailedMessage(const QString &kind, const QString &detail) const;
    Q_INVOKABLE QString siteCheckMessage(const QString &problem) const;
    Q_INVOKABLE QString validationMessage(const QString &code) const;

    Q_INVOKABLE void copyToClipboard(const QString &text) const;
    /** Opens a link in the system browser (portal in Flatpak and Snap). */
    Q_INVOKABLE bool openExternal(const QString &url) const;
    Q_INVOKABLE void mailLink(const QString &title, const QString &url) const;
    /** Parses a route or deep link (spec 3.3) into {screen, ...}. */
    Q_INVOKABLE QVariantMap parseRoute(const QString &route) const;
    Q_INVOKABLE QString deepLink(const QString &path) const { return m_config.urlScheme + QLatin1Char(':') + path; }

    /** A link or command-line argument that reached the app: an OAuth redirect or a route. */
    void openUrl(const QUrl &url);
    std::function<bool(const QUrl &)> oauthHandler;

Q_SIGNALS:
    void appearanceChanged();
    void textScaleChanged();
    void uiLanguageChanged();
    /** A route to show (deep link, command line), spec 3.3. */
    void navigate(const QVariantMap &route);

private:
    QString schemePath(const QString &variant);
    AppConfig m_config;
    QString m_appId;
    QColor m_brand, m_onBrand;
    QString m_appearance;
    bool m_dark = false;
    double m_textScale = 0;
    double m_systemPointSize = 0;
    QString m_uiLanguage, m_startLanguage;
};

} // namespace Exp
