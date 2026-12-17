// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include "core/apierror.h"

#include <QByteArray>
#include <QHash>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QObject>
#include <QUrlQuery>
#include <QVariantMap>
#include <functional>

namespace Exp {

class AuthManager;
class SiteManager;

struct Response {
    int status = 0;
    QByteArray body;
    QHash<QByteArray, QByteArray> headers; // lower-case names
    ApiError error;
    QByteArray header(const char *name) const { return headers.value(QByteArray(name).toLower()); }
    QJsonObject json() const;
};

/**
 * The operations of the core content contract (docs/spec.md 5.1), sent through the generated client
 * se7enxweb/exponentialcms-client-qt so the app speaks exactly the kernel's contract.
 */
enum class ContentOp { Version, Classes, Class, Content, Location, Children, Resolve, Search };

struct ContentCall {
    ContentOp op = ContentOp::Version;
    qint64 id = 0;          // content or location id
    QString identifier;     // class identifier, or the path of Resolve
    QString q;              // Search
    QString classes;        // Children, Search: class filter (comma separated)
    QString lang;
    QString imageAliases;
    int limit = 0, offset = 0;
    QString sort, order;
    qint64 parent = 0;      // Search below a location
    QByteArray ifNoneMatch; // Content, Location, Resolve (the other operations have no If-None-Match in the contract)
    /** The canonical path + query, used as the cache key. */
    QString cacheKeyPath() const;
};

/**
 * Every request of the app: the core contract through the generated client, GraphQL (writes, sessions) and the
 * feature-set operations (plain HTTP + JSON, gap G1). Adds the token of the site (refreshed when due, once more after a
 * 401) and X-Siteaccess when a site entry names one.
 */
class ApiClient : public QObject
{
    Q_OBJECT
public:
    using Callback = std::function<void(const Response &)>;

    ApiClient(SiteManager *sites, AuthManager *auth, QNetworkAccessManager *nam, QObject *parent = nullptr);

    QNetworkAccessManager *nam() const { return m_nam; }

    void content(const QString &siteId, const ContentCall &call, Callback done, bool authenticated = true);

    /** A feature-set operation: method GET/POST/DELETE, path below /api/content/v1 ("/health/status"). */
    void operation(const QString &siteId, const QByteArray &method, const QString &path, const QUrlQuery &query,
                   const QJsonObject &body, Callback done);

    struct Upload {
        QString variable; // "file" or "fields.2.upload"
        QString filePath;
        QString mimeType;
    };
    /**
     * A GraphQL request (POST {site}/api/graphql). With uploads, a GraphQL multipart request
     * (operations + map + the files). GraphQL errors arrive in Response::error with their code.
     */
    void graphql(const QString &siteId, const QString &document, const QVariantMap &variables, Callback done,
                 const QList<Upload> &uploads = {}, std::function<void(qint64, qint64)> progress = {});

    /** PUT a file to a signed upload address (media uploads): no key is sent, only the given headers. */
    void putFile(const QUrl &url, const QHash<QByteArray, QByteArray> &headers, const QString &path, Callback done);

    /** A GraphQL document of contract/graphql by operation name ("CreateContent"), built into the app. */
    static QString document(const QString &operationName);

Q_SIGNALS:
    /** A request reached the site (online) or failed without an answer (offline). */
    void reachability(const QString &siteId, bool online);

private:
    void send(const QString &siteId, std::function<void(const QString &token, Callback)> perform, Callback done, bool retryOn401);
    void raw(const QString &siteId, const QByteArray &method, const QUrl &url, const QByteArray &body,
             const QByteArray &contentType, Callback done);
    QString base(const QString &siteId) const;
    QString siteaccess(const QString &siteId) const;

    SiteManager *m_sites;
    AuthManager *m_auth;
    QNetworkAccessManager *m_nam;
};

} // namespace Exp
