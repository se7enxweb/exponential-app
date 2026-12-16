// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include "core/appconfig.h"

#include <QAbstractListModel>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QSettings>

namespace Exp {

/**
 * The sites of docs/spec.md section 7: those of the white-label configuration plus the ones the user added (unless
 * the configuration locks the list). Each site has its own session, cache, bookmarks and offline store.
 */
class SiteManager : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QString currentSiteId READ currentSiteId WRITE setCurrentSiteId NOTIFY currentSiteChanged)
    Q_PROPERTY(QVariantMap currentSite READ currentSite NOTIFY currentSiteChanged)
    Q_PROPERTY(bool allowUserSites READ allowUserSites CONSTANT)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(bool checking READ checking NOTIFY checkingChanged)

public:
    enum Roles { IdRole = Qt::UserRole + 1, NameRole, BaseUrlRole, HostRole, SiteaccessRole, ClientIdRole, FromConfigRole,
                 LoopbackRole, IsDefaultRole, IsCurrentRole };

    SiteManager(const AppConfig &config, QNetworkAccessManager *nam, QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString currentSiteId() const { return m_current; }
    void setCurrentSiteId(const QString &id);
    QVariantMap currentSite() const;
    const SiteEntry *site(const QString &id) const;
    const SiteEntry *current() const { return site(m_current); }
    bool allowUserSites() const { return m_config.allowUserSites; }
    bool checking() const { return m_checking; }

    /** Checks a URL the user typed: GET {url}/api/content/v1/version, then the root name. Emits checked(). */
    Q_INVOKABLE void check(const QString &url);
    Q_INVOKABLE void cancelCheck();
    /** Adds the site of the last successful check(); returns its id. */
    Q_INVOKABLE QString add(const QVariantMap &site);
    Q_INVOKABLE void remove(const QString &id);
    Q_INVOKABLE void move(int from, int to);
    Q_INVOKABLE void setDefault(const QString &id);
    Q_INVOKABLE void update(const QString &id, const QVariantMap &changes);
    Q_INVOKABLE QString defaultSiteId() const { return m_default; }

    /** The last mode per site (spec 2: "the last used mode per site is remembered"). */
    Q_INVOKABLE QString lastMode(const QString &id) const;
    Q_INVOKABLE void setLastMode(const QString &id, const QString &mode);

    static QVariantMap toVariant(const SiteEntry &s);
    /** http:// sites (debug builds and tests only; spec 7). */
    void setAllowInsecure(bool allow) { m_allowHttp = allow; }

Q_SIGNALS:
    void currentSiteChanged();
    void countChanged();
    void checkingChanged();
    /** result: {ok, problem: unreachable|notExponential|disabled|tooOld|invalidUrl|duplicate, baseUrl, name, id, kernel} */
    void checked(const QVariantMap &result);
    void siteRemoved(const QString &id);

private:
    void load();
    void save();
    void finishCheck(const QVariantMap &result);

    AppConfig m_config;
    QNetworkAccessManager *m_nam;
    QList<SiteEntry> m_sites;
    QString m_current;
    QString m_default;
    QSettings m_settings;
    bool m_checking = false;
#ifdef EXP_DEBUG_BUILD
    bool m_allowHttp = true;
#else
    bool m_allowHttp = false;
#endif
    QPointer<class QNetworkReply> m_checkReply;
};

} // namespace Exp
