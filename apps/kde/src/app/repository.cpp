// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "repository.h"
#include "authmanager.h"
#include "sitemanager.h"
#include "core/appconfig.h"
#include "core/fieldcodec.h"
#include "core/richtext.h"

#include <KFormat>
#include <KLocalizedString>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLocale>
#include <QNetworkReply>
#include <QSettings>

namespace Exp {

namespace {

constexpr int ChildrenPageSize = 25;

QString collectText(const QJsonValue &v, int depth = 0)
{
    if (depth > 4)
        return {};
    if (v.isString())
        return v.toString().size() < 400 ? v.toString() : v.toString().left(400);
    if (v.isObject()) {
        const auto o = v.toObject();
        if (o.contains(QStringLiteral("text")) && o.value(QStringLiteral("text")).isString())
            return o.value(QStringLiteral("text")).toString().left(4000);
        QString out;
        for (auto it = o.begin(); it != o.end(); ++it) {
            if (it.key() == QStringLiteral("url") || it.key() == QStringLiteral("href") || it.key() == QStringLiteral("xml")
                || it.key() == QStringLiteral("html") || it.key() == QStringLiteral("variations"))
                continue;
            out += QLatin1Char(' ') + collectText(it.value(), depth + 1);
        }
        return out;
    }
    if (v.isArray()) {
        QString out;
        for (const auto &e : v.toArray())
            out += QLatin1Char(' ') + collectText(e, depth + 1);
        return out;
    }
    return {};
}

void collectImages(const QJsonValue &v, QStringList *urls, const QStringList &aliases)
{
    if (v.isArray()) {
        for (const auto &e : v.toArray())
            collectImages(e, urls, aliases);
        return;
    }
    if (!v.isObject())
        return;
    const auto o = v.toObject();
    if (o.contains(QStringLiteral("variations"))) {
        bool found = false;
        for (const auto &var : o.value(QStringLiteral("variations")).toArray()) {
            const auto vo = var.toObject();
            if (aliases.contains(vo.value(QStringLiteral("alias")).toString()) && !vo.value(QStringLiteral("url")).toString().isEmpty()) {
                urls->append(vo.value(QStringLiteral("url")).toString());
                found = true;
            }
        }
        if (!found && !o.value(QStringLiteral("url")).toString().isEmpty())
            urls->append(o.value(QStringLiteral("url")).toString());
        return;
    }
    for (auto it = o.begin(); it != o.end(); ++it)
        collectImages(it.value(), urls, aliases);
}

} // namespace

Repository::Repository(SiteManager *sites, AuthManager *auth, ApiClient *api, const QString &cachePath, QObject *parent)
    : QObject(parent)
    , m_sites(sites)
    , m_auth(auth)
    , m_api(api)
    , m_cache(std::make_unique<HttpCache>(cachePath))
{
    m_cache->setLimitBytes(QSettings().value(QStringLiteral("Offline/LimitMb"), 200).toLongLong() * 1024 * 1024);
    connect(m_api, &ApiClient::reachability, this, [this](const QString &siteId, bool online) {
        if (siteId == currentSite())
            setOnline(online);
    });
    connect(m_auth, &AuthManager::signedOutOf, this, [this](const QString &siteId) {
        // Sign-out deletes the site's private store (anything fetched with a token, spec 8).
        m_cache->purgePrivate(siteId);
        Q_EMIT offlineChanged();
    });
    connect(m_sites, &SiteManager::siteRemoved, this, [this](const QString &siteId) {
        m_cache->clearSite(siteId, true);
        m_classes.remove(siteId);
        Q_EMIT offlineChanged();
    });
    connect(m_sites, &SiteManager::currentSiteChanged, this, [this] {
        setOnline(true);
        loadClasses(currentSite());
        Q_EMIT classesChanged();
        Q_EMIT offlineChanged();
    });
    connect(m_auth, &AuthManager::signedInTo, this, [this](const QString &siteId) {
        if (siteId == currentSite())
            loadClasses(siteId);
    });
    loadClasses(currentSite());
}

QString Repository::currentSite() const
{
    return m_sites->currentSiteId();
}

void Repository::setOnline(bool o)
{
    if (m_online == o)
        return;
    m_online = o;
    Q_EMIT onlineChanged();
}

QString Repository::key(const QString &siteId, const QString &pathAndQuery) const
{
    return HttpCache::makeKey(siteId, QStringLiteral("GET"), pathAndQuery, m_auth->cacheUser(siteId));
}

QString Repository::imageKey(const QString &siteId, const QString &url) const
{
    // Images are fetched without a token: one entry for every user of the site.
    return HttpCache::makeKey(siteId, QStringLiteral("IMG"), url, QString());
}

void Repository::store(const QString &siteId, const QString &k, const QString &url, const QJsonObject &data, const QByteArray &etag,
                       const QByteArray &body, bool pinned)
{
    HttpCache::Entry e;
    e.key = k;
    e.siteId = siteId;
    e.userId = m_auth->cacheUser(siteId);
    e.url = url;
    e.etag = etag;
    e.body = body;
    e.pinned = pinned;
    e.isPrivate = m_auth->hasSession(siteId);
    if (data.contains(QStringLiteral("classIdentifier"))) {
        e.title = data.value(QStringLiteral("name")).toString();
        e.searchText = QString(e.title + QLatin1Char(' ') + data.value(QStringLiteral("className")).toString() + QLatin1Char(' ')
                               + collectText(data.value(QStringLiteral("fields"))))
                           .simplified()
                           .left(20000);
    }
    m_cache->put(e);
}

void Repository::indexItems(const QString &siteId, const QJsonArray &items)
{
    // Summaries of list items, so offline search and the Saved list know them (no ETag: never revalidated).
    for (const auto &v : items) {
        const auto o = v.toObject();
        const auto id = o.value(QStringLiteral("id")).toInteger();
        if (!id)
            continue;
        const auto path = QStringLiteral("/content/%1").arg(id);
        const auto k = HttpCache::makeKey(siteId, QStringLiteral("ITEM"), path, m_auth->cacheUser(siteId));
        if (m_cache->isPinned(k))
            continue;
        store(siteId, k, path, o, QByteArray(), QJsonDocument(o).toJson(QJsonDocument::Compact));
    }
}

void Repository::fetch(const QString &siteId, ContentCall call, JsonCallback done, bool storeOnly)
{
    const auto path = call.cacheKeyPath();
    const auto k = key(siteId, path);
    const auto cached = m_cache->get(k);
    if (cached) {
        done(QJsonDocument::fromJson(cached->body).object(), true, storeOnly, ApiError{});
        if (storeOnly)
            return;
        if (call.op == ContentOp::Content || call.op == ContentOp::Location || call.op == ContentOp::Resolve)
            call.ifNoneMatch = cached->etag;
    } else if (storeOnly) {
        ApiError e;
        e.kind = ApiError::Network;
        done({}, true, true, e);
        return;
    }
    const bool hadCache = cached.has_value();
    m_api->content(siteId, call, [this, siteId, k, path, done, hadCache, call](const Response &r) {
        if (r.status == 304 && hadCache) {
            m_cache->revalidated(k);
            const auto again = m_cache->get(k, false);
            done(again ? QJsonDocument::fromJson(again->body).object() : QJsonObject(), false, true, ApiError{});
            return;
        }
        if (r.error.isError()) {
            done({}, false, true, r.error);
            return;
        }
        const auto obj = r.json();
        store(siteId, k, path, obj, r.header("etag"), r.body);
        if (call.op == ContentOp::Children || call.op == ContentOp::Search)
            indexItems(siteId, obj.value(QStringLiteral("items")).toArray());
        m_cache->evict();
        done(obj, false, true, ApiError{});
    });
}

Query *Repository::contentQuery(const ContentCall &call)
{
    auto *q = new Query();
    const auto siteId = currentSite();
    q->refresher = [this, call, siteId](Query *query) {
        QPointer<Query> guard(query);
        query->setLoading(true);
        fetch(siteId, call, [guard](const QJsonObject &data, bool fromStore, bool final, const ApiError &error) {
            if (!guard)
                return;
            if (!error.isError()) {
                guard->setData(data.toVariantMap(), fromStore ? QDateTime() : QDateTime::currentDateTimeUtc(), fromStore);
            } else if (error.kind == ApiError::Network && guard->hasData()) {
                guard->setOffline(true);
            } else {
                guard->setError(error.toVariant());
            }
            if (final)
                guard->setLoading(false);
        });
    };
    q->refresh();
    return q;
}

Query *Repository::home()
{
    return resolve(QStringLiteral("/"));
}

Query *Repository::location(int locationId)
{
    ContentCall c;
    c.op = ContentOp::Location;
    c.id = locationId;
    c.imageAliases = AppConfig::builtIn().imageAlias + QLatin1Char(',') + AppConfig::builtIn().thumbnailAlias;
    return contentQuery(c);
}

Query *Repository::content(int contentId)
{
    ContentCall c;
    c.op = ContentOp::Content;
    c.id = contentId;
    c.imageAliases = AppConfig::builtIn().imageAlias + QLatin1Char(',') + AppConfig::builtIn().thumbnailAlias;
    return contentQuery(c);
}

Query *Repository::resolve(const QString &path)
{
    ContentCall c;
    c.op = ContentOp::Resolve;
    c.identifier = path.isEmpty() ? QStringLiteral("/") : path;
    c.imageAliases = AppConfig::builtIn().imageAlias + QLatin1Char(',') + AppConfig::builtIn().thumbnailAlias;
    return contentQuery(c);
}

Query *Repository::classes()
{
    ContentCall c;
    c.op = ContentOp::Classes;
    return contentQuery(c);
}

Query *Repository::contentClass(const QString &identifier)
{
    ContentCall c;
    c.op = ContentOp::Class;
    c.identifier = identifier;
    return contentQuery(c);
}

Query *Repository::version()
{
    ContentCall c;
    c.op = ContentOp::Version;
    return contentQuery(c);
}

void Repository::loadClasses(const QString &siteId)
{
    if (siteId.isEmpty())
        return;
    ContentCall c;
    c.op = ContentOp::Classes;
    fetch(siteId, c, [this, siteId](const QJsonObject &data, bool, bool, const ApiError &error) {
        if (error.isError())
            return;
        QVariantMap map;
        for (const auto &v : data.value(QStringLiteral("items")).toArray()) {
            const auto o = v.toObject();
            map.insert(o.value(QStringLiteral("identifier")).toString(), o.toVariantMap());
        }
        if (map.isEmpty())
            return;
        m_classes.insert(siteId, map);
        if (siteId == currentSite())
            Q_EMIT classesChanged();
    });
}

bool Repository::isContainer(const QString &classIdentifier) const
{
    return m_classes.value(currentSite()).value(classIdentifier).toMap().value(QStringLiteral("container")).toBool();
}

Query *Repository::operation(const QString &method, const QString &path, const QVariantMap &query, const QVariantMap &body)
{
    auto *q = new Query();
    const auto siteId = currentSite();
    QUrlQuery uq;
    for (auto it = query.begin(); it != query.end(); ++it) {
        if (it.value().isValid() && !it.value().toString().isEmpty())
            uq.addQueryItem(it.key(), it.value().toString());
    }
    const auto m = method.toUpper().toLatin1();
    q->refresher = [this, siteId, m, path, uq, body](Query *query) {
        QPointer<Query> guard(query);
        query->setLoading(true);
        m_api->operation(siteId, m, path, uq, QJsonObject::fromVariantMap(body), [guard](const Response &r) {
            if (!guard)
                return;
            if (r.error.isError()) {
                guard->setError(r.error.toVariant());
                guard->setLoading(false);
                Q_EMIT guard->finished(false);
                return;
            }
            guard->setData(QJsonDocument::fromJson(r.body).toVariant(), QDateTime::currentDateTimeUtc(), false);
            guard->setLoading(false);
            Q_EMIT guard->finished(true);
        });
    };
    q->refresh();
    return q;
}

Query *Repository::graphql(const QString &operationName, const QVariantMap &variables)
{
    auto *q = new Query();
    const auto siteId = currentSite();
    const auto document = ApiClient::document(operationName);
    q->refresher = [this, siteId, document, variables, operationName](Query *query) {
        QPointer<Query> guard(query);
        if (document.isEmpty()) {
            ApiError e;
            e.kind = ApiError::Unknown;
            e.code = QStringLiteral("unknown_document");
            e.detail = operationName;
            query->setError(e.toVariant());
            Q_EMIT query->finished(false);
            return;
        }
        query->setLoading(true);
        m_api->graphql(siteId, document, variables, [guard](const Response &r) {
            if (!guard)
                return;
            if (r.error.isError()) {
                guard->setError(r.error.toVariant());
                guard->setLoading(false);
                Q_EMIT guard->finished(false);
                return;
            }
            guard->setData(r.json().value(QStringLiteral("data")).toObject().toVariantMap(), QDateTime::currentDateTimeUtc(), false);
            guard->setLoading(false);
            Q_EMIT guard->finished(true);
        });
    };
    q->refresh();
    return q;
}

qint64 Repository::offlineBytes() const
{
    return m_cache->siteBytes(currentSite());
}

int Repository::offlineLimitMb() const
{
    return int(m_cache->limitBytes() / (1024 * 1024));
}

void Repository::setOfflineLimitMb(int mb)
{
    m_cache->setLimitBytes(qint64(mb) * 1024 * 1024);
    QSettings().setValue(QStringLiteral("Offline/LimitMb"), offlineLimitMb());
    Q_EMIT offlineChanged();
}

bool Repository::isPinned(int locationId) const
{
    ContentCall c;
    c.op = ContentOp::Location;
    c.id = locationId;
    c.imageAliases = AppConfig::builtIn().imageAlias + QLatin1Char(',') + AppConfig::builtIn().thumbnailAlias;
    return m_cache->isPinned(key(currentSite(), c.cacheKeyPath()));
}

void Repository::pinImages(const QString &siteId, const QJsonObject &content, bool pinned)
{
    QStringList urls;
    collectImages(content.value(QStringLiteral("fields")), &urls,
                  {AppConfig::builtIn().imageAlias, AppConfig::builtIn().thumbnailAlias});
    for (const auto &url : std::as_const(urls)) {
        const auto k = imageKey(siteId, url);
        if (!pinned) {
            m_cache->setPinned(k, false);
            continue;
        }
        if (m_cache->get(k, false)) {
            m_cache->setPinned(k, true);
            continue;
        }
        fetchImage(url, [this, k](const QByteArray &bytes) {
            if (!bytes.isEmpty())
                m_cache->setPinned(k, true);
        });
    }
}

void Repository::setPinned(int locationId, bool pinned)
{
    const auto siteId = currentSite();
    ContentCall loc;
    loc.op = ContentOp::Location;
    loc.id = locationId;
    loc.imageAliases = AppConfig::builtIn().imageAlias + QLatin1Char(',') + AppConfig::builtIn().thumbnailAlias;
    // The first 50 children, as the two first pages the lists ask for (same keys: R2 shows them offline).
    QList<ContentCall> pages;
    for (int offset : {0, 25}) {
        ContentCall c;
        c.op = ContentOp::Children;
        c.id = locationId;
        c.limit = 25;
        c.offset = offset;
        c.imageAliases = AppConfig::builtIn().thumbnailAlias;
        pages.append(c);
    }
    const auto locKey = key(siteId, loc.cacheKeyPath());
    if (!pinned) {
        m_cache->setPinned(locKey, false);
        for (const auto &c : std::as_const(pages))
            m_cache->setPinned(key(siteId, c.cacheKeyPath()), false);
        if (const auto e = m_cache->get(locKey, false))
            pinImages(siteId, QJsonDocument::fromJson(e->body).object(), false);
        Q_EMIT offlineChanged();
        return;
    }
    fetch(siteId, loc, [this, siteId, locKey, pages](const QJsonObject &data, bool, bool final, const ApiError &error) {
        if (!final || error.isError() || data.isEmpty())
            return;
        m_cache->setPinned(locKey, true);
        pinImages(siteId, data, true);
        if (isContainer(data.value(QStringLiteral("classIdentifier")).toString())) {
            for (const auto &c : pages) {
                const auto k = key(siteId, c.cacheKeyPath());
                fetch(siteId, c, [this, k](const QJsonObject &page, bool, bool final, const ApiError &error) {
                    if (final && !error.isError() && !page.value(QStringLiteral("items")).toArray().isEmpty()) {
                        m_cache->setPinned(k, true);
                        Q_EMIT offlineChanged();
                    }
                });
            }
        }
        Q_EMIT offlineChanged();
    });
}

void Repository::refreshPinned()
{
    const auto siteId = currentSite();
    for (const auto &e : m_cache->pinned(siteId)) {
        const auto data = QJsonDocument::fromJson(e.body).object();
        const auto loc = data.value(QStringLiteral("location")).toObject().value(QStringLiteral("id")).toInt();
        if (loc > 0 && !e.title.isEmpty())
            setPinned(loc, true);
    }
}

QVariantList Repository::pinnedItems() const
{
    QVariantList out;
    for (const auto &e : m_cache->pinned(currentSite())) {
        if (e.title.isEmpty() || e.key.contains(QStringLiteral("\x1fITEM\x1f")))
            continue;
        auto m = QJsonDocument::fromJson(e.body).object().toVariantMap();
        m.insert(QStringLiteral("bytes"), e.bytes());
        m.insert(QStringLiteral("fetchedAt"), e.fetchedAt);
        out.append(m);
    }
    return out;
}

void Repository::clearOffline(bool includePinned)
{
    m_cache->clearSite(currentSite(), includePinned);
    Q_EMIT offlineChanged();
}

QVariantList Repository::localSearch(const QString &query, int limit) const
{
    QVariantList out;
    QSet<qint64> seen;
    for (const auto &e : m_cache->search(currentSite(), query, limit * 2)) {
        const auto o = QJsonDocument::fromJson(e.body).object();
        const auto id = o.value(QStringLiteral("id")).toInteger();
        if (!id || seen.contains(id))
            continue;
        seen.insert(id);
        out.append(o.toVariantMap());
        if (out.size() >= limit)
            break;
    }
    return out;
}

QVariantList Repository::richText(const QString &html) const
{
    const auto *s = m_sites->current();
    return RichText::toBlocks(html, s ? s->baseUrl : QString());
}

QString Repository::plainText(const QString &html) const
{
    return RichText::plainText(html);
}

QString Repository::fieldEditor(const QString &datatype) const
{
    return FieldCodec::editorFor(datatype);
}

QString Repository::image(const QString &url) const
{
    if (url.isEmpty())
        return {};
    const auto *s = m_sites->current();
    const auto absolute = s ? QUrl(s->baseUrl + QLatin1Char('/')).resolved(QUrl(url)).toString() : url;
    return QStringLiteral("image://exp/") + QString::fromLatin1(QUrl::toPercentEncoding(absolute));
}

QString Repository::imageVariation(const QVariant &imageValue, const QString &alias) const
{
    const auto m = imageValue.toMap();
    for (const auto &v : m.value(QStringLiteral("variations")).toList()) {
        const auto vm = v.toMap();
        if (vm.value(QStringLiteral("alias")).toString() == alias && !vm.value(QStringLiteral("url")).toString().isEmpty())
            return vm.value(QStringLiteral("url")).toString();
    }
    return m.value(QStringLiteral("url")).toString();
}

void Repository::fetchImage(const QString &url, std::function<void(const QByteArray &)> done)
{
    const auto siteId = currentSite();
    const auto k = imageKey(siteId, url);
    if (const auto e = m_cache->get(k)) {
        done(e->body);
        return;
    }
    QNetworkRequest req{QUrl(url)};
    req.setTransferTimeout(30000);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    auto *reply = m_api->nam()->get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, siteId, k, url, done] {
        reply->deleteLater();
        const auto bytes = reply->readAll();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (reply->error() != QNetworkReply::NoError || status != 200 || bytes.isEmpty()) {
            done({});
            return;
        }
        HttpCache::Entry e;
        e.key = k;
        e.siteId = siteId;
        e.url = url;
        e.body = bytes;
        e.etag = reply->rawHeader("ETag");
        m_cache->put(e);
        m_cache->evict();
        done(bytes);
    });
}

QString Repository::formatBytes(qint64 bytes) const
{
    return KFormat().formatByteSize(double(bytes), 1);
}

QString Repository::formatDate(const QString &isoDate, bool withTime) const
{
    const auto dt = QDateTime::fromString(isoDate, Qt::ISODate);
    if (!dt.isValid())
        return {};
    return withTime ? QLocale().toString(dt.toLocalTime(), QLocale::ShortFormat) : QLocale().toString(dt.toLocalTime().date(), QLocale::ShortFormat);
}

QString Repository::relativeTime(const QDateTime &when) const
{
    if (!when.isValid())
        return {};
    return KFormat().formatRelativeDateTime(when.toLocalTime(), QLocale::ShortFormat);
}

bool Repository::isSameSite(const QString &url) const
{
    const auto *s = m_sites->current();
    if (!s)
        return false;
    const QUrl u(url), base(s->baseUrl);
    return u.host().compare(base.host(), Qt::CaseInsensitive) == 0 && u.path().startsWith(base.path());
}

QString Repository::routeForLink(const QString &url) const
{
    if (!isSameSite(url))
        return {};
    const auto *s = m_sites->current();
    QString path = QUrl(url).path().mid(QUrl(s->baseUrl).path().size());
    if (path.isEmpty())
        path = QStringLiteral("/");
    return path == QStringLiteral("/") ? QStringLiteral("/") : QStringLiteral("/path") + path;
}

} // namespace Exp
