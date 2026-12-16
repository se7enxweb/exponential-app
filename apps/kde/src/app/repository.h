// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include "apiclient.h"
#include "core/httpcache.h"
#include "query.h"

#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <memory>

namespace Exp {

class AuthManager;
class SiteManager;

/**
 * Reads of the Reader mode through the offline store (docs/spec.md 5.2 and 8), feature-set operations and GraphQL
 * documents for QML. One instance; it always works for the current site.
 */
class Repository : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool online READ online NOTIFY onlineChanged)
    Q_PROPERTY(qint64 offlineBytes READ offlineBytes NOTIFY offlineChanged)
    Q_PROPERTY(int offlineLimitMb READ offlineLimitMb WRITE setOfflineLimitMb NOTIFY offlineChanged)
    Q_PROPERTY(QVariantList pinnedItems READ pinnedItems NOTIFY offlineChanged)
    Q_PROPERTY(QVariantMap classMap READ classMap NOTIFY classesChanged)

public:
    Repository(SiteManager *sites, AuthManager *auth, ApiClient *api, const QString &cachePath, QObject *parent = nullptr);

    bool online() const { return m_online; }
    qint64 offlineBytes() const;
    int offlineLimitMb() const;
    void setOfflineLimitMb(int mb);
    QVariantList pinnedItems() const;
    QVariantMap classMap() const { return m_classes.value(currentSite()); }

    HttpCache *cache() const { return m_cache.get(); }
    ApiClient *api() const { return m_api; }
    QString currentSite() const;

    // Core contract (cached, stale-while-revalidate)
    Q_INVOKABLE Exp::Query *home();
    Q_INVOKABLE Exp::Query *location(int locationId);
    Q_INVOKABLE Exp::Query *content(int contentId);
    Q_INVOKABLE Exp::Query *resolve(const QString &path);
    Q_INVOKABLE Exp::Query *classes();
    Q_INVOKABLE Exp::Query *contentClass(const QString &identifier);
    Q_INVOKABLE Exp::Query *version();

    /** A feature-set operation (never cached: admin data may be personal, spec 16). */
    Q_INVOKABLE Exp::Query *operation(const QString &method, const QString &path, const QVariantMap &query = {},
                                      const QVariantMap &body = {});
    /** A GraphQL document of contract/graphql by operation name; data = the "data" object. */
    Q_INVOKABLE Exp::Query *graphql(const QString &operationName, const QVariantMap &variables = {});

    // Offline
    Q_INVOKABLE bool isPinned(int locationId) const;
    /** Saves (or releases) a location for offline reading: the content, its images and its first 50 children. */
    Q_INVOKABLE void setPinned(int locationId, bool pinned);
    Q_INVOKABLE void refreshPinned();
    Q_INVOKABLE void clearOffline(bool includePinned);
    /** Offline search over the names and text of stored content (spec R4 offline). */
    Q_INVOKABLE QVariantList localSearch(const QString &query, int limit = 50) const;

    // Helpers for the pages
    Q_INVOKABLE QVariantList richText(const QString &html) const;
    Q_INVOKABLE QString plainText(const QString &html) const;
    Q_INVOKABLE QString fieldEditor(const QString &datatype) const;
    Q_INVOKABLE bool isContainer(const QString &classIdentifier) const;
    /** The image URL as served by the offline image provider (image://exp/...). */
    Q_INVOKABLE QString image(const QString &url) const;
    /** A variation of an Image field value: the alias' URL, or the original. */
    Q_INVOKABLE QString imageVariation(const QVariant &imageValue, const QString &alias) const;
    Q_INVOKABLE QString formatBytes(qint64 bytes) const;
    Q_INVOKABLE QString formatDate(const QString &isoDate, bool withTime = false) const;
    Q_INVOKABLE QString relativeTime(const QDateTime &when) const;
    Q_INVOKABLE bool isSameSite(const QString &url) const;
    /** The route of a same-site link (/path/...), or "" for an external link. */
    Q_INVOKABLE QString routeForLink(const QString &url) const;

    // For the list models and the image provider
    using JsonCallback = std::function<void(const QJsonObject &data, bool fromStore, bool final, const ApiError &error)>;
    void fetch(const QString &siteId, ContentCall call, JsonCallback done, bool storeOnly = false);
    void fetchImage(const QString &url, std::function<void(const QByteArray &bytes)> done);

Q_SIGNALS:
    void onlineChanged();
    void offlineChanged();
    void classesChanged();

private:
    Query *contentQuery(const ContentCall &call);
    void loadClasses(const QString &siteId);
    void store(const QString &siteId, const QString &key, const QString &url, const QJsonObject &data, const QByteArray &etag,
               const QByteArray &body, bool pinned = false);
    void indexItems(const QString &siteId, const QJsonArray &items);
    QString key(const QString &siteId, const QString &pathAndQuery) const;
    QString imageKey(const QString &siteId, const QString &url) const;
    void setOnline(bool o);
    void pinImages(const QString &siteId, const QJsonObject &content, bool pinned);

    SiteManager *m_sites;
    AuthManager *m_auth;
    ApiClient *m_api;
    std::unique_ptr<HttpCache> m_cache;
    QHash<QString, QVariantMap> m_classes; // site -> identifier -> {name, container, ...}
    bool m_online = true;
};

} // namespace Exp
