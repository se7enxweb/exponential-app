// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "apiclient.h"
#include "authmanager.h"
#include "sitemanager.h"

#include <ExpClassesApi.h>
#include <ExpContentApi.h>
#include <ExpContractApi.h>

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHttpMultiPart>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMimeDatabase>
#include <QNetworkReply>
#include <QRegularExpression>

namespace Exp {

QJsonObject Response::json() const
{
    return QJsonDocument::fromJson(body).object();
}

QString ContentCall::cacheKeyPath() const
{
    QUrlQuery q;
    auto add = [&q](const char *k, const QString &v) {
        if (!v.isEmpty())
            q.addQueryItem(QLatin1String(k), v);
    };
    QString path;
    switch (op) {
    case ContentOp::Version: path = QStringLiteral("/version"); break;
    case ContentOp::Classes: path = QStringLiteral("/classes"); break;
    case ContentOp::Class: path = QStringLiteral("/classes/") + identifier; break;
    case ContentOp::Content: path = QStringLiteral("/content/%1").arg(id); break;
    case ContentOp::Location: path = QStringLiteral("/locations/%1").arg(id); break;
    case ContentOp::Children: path = QStringLiteral("/locations/%1/children").arg(id); break;
    case ContentOp::Resolve: path = QStringLiteral("/resolve"); add("path", identifier); break;
    case ContentOp::Search: path = QStringLiteral("/search"); add("q", this->q); break;
    }
    add("class", classes);
    add("lang", lang);
    add("imageAliases", imageAliases);
    if (limit)
        add("limit", QString::number(limit));
    if (offset)
        add("offset", QString::number(offset));
    add("sort", sort);
    add("order", order);
    if (parent)
        add("parent", QString::number(parent));
    const auto qs = q.toString(QUrl::FullyEncoded);
    return qs.isEmpty() ? path : path + QLatin1Char('?') + qs;
}

ApiClient::ApiClient(SiteManager *sites, AuthManager *auth, QNetworkAccessManager *nam, QObject *parent)
    : QObject(parent)
    , m_sites(sites)
    , m_auth(auth)
    , m_nam(nam)
{
}

QString ApiClient::base(const QString &siteId) const
{
    const auto *s = m_sites->site(siteId);
    return s ? s->baseUrl : QString();
}

QString ApiClient::siteaccess(const QString &siteId) const
{
    const auto *s = m_sites->site(siteId);
    return s ? s->siteaccess : QString();
}

void ApiClient::send(const QString &siteId, std::function<void(const QString &, Callback)> perform, Callback done, bool retryOn401)
{
    m_auth->withToken(siteId, [this, siteId, perform, done, retryOn401](const QString &token) {
        perform(token, [this, siteId, perform, done, retryOn401, token](const Response &r) {
            Q_EMIT reachability(siteId, r.status != 0);
            if (r.status == 401 && retryOn401 && !token.isEmpty()) {
                // invalid_token / expired_token: refresh once, then the same request again (spec 15)
                m_auth->handleUnauthorized(siteId, [perform, done](const QString &fresh) {
                    perform(fresh, done);
                });
                return;
            }
            done(r);
        });
    });
}

namespace {

QHash<QByteArray, QByteArray> lowerHeaders(const QMap<QString, QString> &in)
{
    QHash<QByteArray, QByteArray> out;
    for (auto it = in.begin(); it != in.end(); ++it)
        out.insert(it.key().toLatin1().toLower(), it.value().toLatin1());
    return out;
}

template<typename Api>
void configure(Api *api, QNetworkAccessManager *nam, const QString &base, const QString &token, const QString &siteaccess)
{
    api->setNetworkAccessManager(nam);
    api->setNewServerForAllOperations(QUrl(base + QStringLiteral("/api/content/v1")));
    api->setTimeOut(30000);
    api->addHeaders(QStringLiteral("Accept"), QStringLiteral("application/json"));
    if (!token.isEmpty())
        api->setBearerToken(token);
    if (!siteaccess.isEmpty())
        api->addHeaders(QStringLiteral("X-Siteaccess"), siteaccess);
    api->enableResponseCompression();
}

template<typename Api, typename Ok, typename Err>
void wire(Api *api, Ok okSignal, Err errSignal, ApiClient::Callback done)
{
    using namespace exponential;
    auto finish = [api, done](ExpHttpRequestWorker *worker) {
        Response r;
        r.status = worker->getHttpResponseCode() < 0 ? 0 : worker->getHttpResponseCode();
        r.body = worker->response;
        r.headers = lowerHeaders(worker->getResponseHeaders());
        if (worker->error_type == QNetworkReply::TimeoutError || worker->error_type == QNetworkReply::OperationCanceledError)
            r.status = 0;
        r.error = ApiError::fromHttp(r.status, r.body, r.header("x-request-id"), r.header("retry-after"));
        api->deleteLater();
        done(r);
    };
    QObject::connect(api, okSignal, api, [finish](ExpHttpRequestWorker *worker, auto) { finish(worker); });
    QObject::connect(api, errSignal, api, [finish](ExpHttpRequestWorker *worker, QNetworkReply::NetworkError, const QString &) { finish(worker); });
}

template<typename T>
exponential::OptionalParam<T> opt(const T &v, bool has)
{
    return has ? exponential::OptionalParam<T>(v) : exponential::OptionalParam<T>();
}

} // namespace

void ApiClient::content(const QString &siteId, const ContentCall &c, Callback done, bool authenticated)
{
    using namespace exponential;
    const auto baseUrl = base(siteId);
    if (baseUrl.isEmpty()) {
        Response r;
        r.error.kind = ApiError::NotFound;
        done(r);
        return;
    }
    const auto sa = siteaccess(siteId);
    auto perform = [this, c, baseUrl, sa](const QString &token, Callback cb) {
        const auto lang = opt(c.lang, !c.lang.isEmpty());
        const auto aliases = opt(c.imageAliases, !c.imageAliases.isEmpty());
        const auto inm = opt(QString::fromLatin1(c.ifNoneMatch), !c.ifNoneMatch.isEmpty());
        switch (c.op) {
        case ContentOp::Version: {
            auto *api = new ExpContractApi();
            configure(api, m_nam, baseUrl, token, sa);
            if (!c.ifNoneMatch.isEmpty())
                api->addHeaders(QStringLiteral("If-None-Match"), QString::fromLatin1(c.ifNoneMatch)); // one API object per request
            wire(api, &ExpContractApi::getVersionSignalFull, &ExpContractApi::getVersionSignalErrorFull, cb);
            api->getVersion();
            break;
        }
        case ContentOp::Classes: {
            auto *api = new ExpClassesApi();
            configure(api, m_nam, baseUrl, token, sa);
            if (!c.ifNoneMatch.isEmpty())
                api->addHeaders(QStringLiteral("If-None-Match"), QString::fromLatin1(c.ifNoneMatch)); // one API object per request
            wire(api, &ExpClassesApi::listClassesSignalFull, &ExpClassesApi::listClassesSignalErrorFull, cb);
            api->listClasses();
            break;
        }
        case ContentOp::Class: {
            auto *api = new ExpClassesApi();
            configure(api, m_nam, baseUrl, token, sa);
            if (!c.ifNoneMatch.isEmpty())
                api->addHeaders(QStringLiteral("If-None-Match"), QString::fromLatin1(c.ifNoneMatch)); // one API object per request
            wire(api, &ExpClassesApi::getClassSignalFull, &ExpClassesApi::getClassSignalErrorFull, cb);
            api->getClass(c.identifier);
            break;
        }
        case ContentOp::Content: {
            auto *api = new ExpContentApi();
            configure(api, m_nam, baseUrl, token, sa);
            wire(api, &ExpContentApi::getContentSignalFull, &ExpContentApi::getContentSignalErrorFull, cb);
            api->getContent(qint32(c.id), lang, aliases, inm);
            break;
        }
        case ContentOp::Location: {
            auto *api = new ExpContentApi();
            configure(api, m_nam, baseUrl, token, sa);
            wire(api, &ExpContentApi::getLocationSignalFull, &ExpContentApi::getLocationSignalErrorFull, cb);
            api->getLocation(qint32(c.id), lang, aliases, inm);
            break;
        }
        case ContentOp::Children: {
            auto *api = new ExpContentApi();
            configure(api, m_nam, baseUrl, token, sa);
            if (!c.ifNoneMatch.isEmpty())
                api->addHeaders(QStringLiteral("If-None-Match"), QString::fromLatin1(c.ifNoneMatch)); // one API object per request
            wire(api, &ExpContentApi::listChildrenSignalFull, &ExpContentApi::listChildrenSignalErrorFull, cb);
            api->listChildren(qint32(c.id), lang, aliases, opt<qint32>(c.limit, c.limit > 0), opt<qint32>(c.offset, c.offset > 0),
                              OptionalParam<QString>(), opt(c.sort, !c.sort.isEmpty()), opt(c.order, !c.order.isEmpty()),
                              opt(c.classes, !c.classes.isEmpty()), OptionalParam<qint32>());
            break;
        }
        case ContentOp::Resolve: {
            auto *api = new ExpContentApi();
            configure(api, m_nam, baseUrl, token, sa);
            wire(api, &ExpContentApi::resolvePathSignalFull, &ExpContentApi::resolvePathSignalErrorFull, cb);
            api->resolvePath(c.identifier, lang, aliases, inm);
            break;
        }
        case ContentOp::Search: {
            auto *api = new ExpContentApi();
            configure(api, m_nam, baseUrl, token, sa);
            if (!c.ifNoneMatch.isEmpty())
                api->addHeaders(QStringLiteral("If-None-Match"), QString::fromLatin1(c.ifNoneMatch)); // one API object per request
            wire(api, &ExpContentApi::searchSignalFull, &ExpContentApi::searchSignalErrorFull, cb);
            api->search(c.q, opt(c.classes, !c.classes.isEmpty()), opt<qint32>(qint32(c.parent), c.parent > 0), lang, aliases,
                        opt<qint32>(c.limit, c.limit > 0), opt<qint32>(c.offset, c.offset > 0), OptionalParam<QString>());
            break;
        }
        }
    };
    if (!authenticated) {
        perform(QString(), done);
        return;
    }
    send(siteId, perform, done, true);
}

void ApiClient::raw(const QString &siteId, const QByteArray &method, const QUrl &url, const QByteArray &body,
                    const QByteArray &contentType, Callback done)
{
    const auto sa = siteaccess(siteId);
    send(siteId,
         [this, method, url, body, contentType, sa](const QString &token, Callback cb) {
             QNetworkRequest req(url);
             req.setRawHeader("Accept", "application/json");
             req.setTransferTimeout(30000);
             if (!contentType.isEmpty())
                 req.setRawHeader("Content-Type", contentType);
             if (!token.isEmpty())
                 req.setRawHeader("Authorization", "Bearer " + token.toUtf8());
             if (!sa.isEmpty())
                 req.setRawHeader("X-Siteaccess", sa.toUtf8());
             auto *reply = m_nam->sendCustomRequest(req, method, body);
             connect(reply, &QNetworkReply::finished, this, [reply, cb] {
                 reply->deleteLater();
                 Response r;
                 r.status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
                 r.body = reply->readAll();
                 for (const auto &[k, v] : reply->rawHeaderPairs())
                     r.headers.insert(k.toLower(), v);
                 r.error = ApiError::fromHttp(r.status, r.body, r.header("x-request-id"), r.header("retry-after"));
                 cb(r);
             });
         },
         done, true);
}

void ApiClient::operation(const QString &siteId, const QByteArray &method, const QString &path, const QUrlQuery &query,
                          const QJsonObject &body, Callback done)
{
    QUrl url(base(siteId) + QStringLiteral("/api/content/v1") + path);
    url.setQuery(query);
    const bool hasBody = method != "GET" && method != "DELETE";
    raw(siteId, method, url, hasBody ? QJsonDocument(body).toJson(QJsonDocument::Compact) : QByteArray(),
        hasBody ? QByteArray("application/json") : QByteArray(), done);
}

void ApiClient::graphql(const QString &siteId, const QString &document, const QVariantMap &variables, Callback done,
                        const QList<Upload> &uploads, std::function<void(qint64, qint64)> progress)
{
    const QUrl url(base(siteId) + QStringLiteral("/api/graphql"));
    auto finish = [done](Response r) {
        if (!r.error.isError() || r.error.kind == ApiError::BadInput) {
            const auto o = r.json();
            const auto errors = o.value(QStringLiteral("errors")).toArray();
            if (!errors.isEmpty())
                r.error = ApiError::fromGraphQL(errors, r.header("x-request-id"));
            else if (r.status >= 200 && r.status < 300)
                r.error = ApiError{};
        }
        done(r);
    };
    QJsonObject ops{{QStringLiteral("query"), document}, {QStringLiteral("variables"), QJsonObject::fromVariantMap(variables)}};
    if (uploads.isEmpty()) {
        raw(siteId, "POST", url, QJsonDocument(ops).toJson(QJsonDocument::Compact), "application/json", finish);
        return;
    }
    // GraphQL multipart request specification: operations, map, then one part per file. Never retried (spec 15).
    const auto sa = siteaccess(siteId);
    m_auth->withToken(siteId, [this, url, ops, uploads, sa, finish, progress](const QString &token) mutable {
        QJsonObject vars = ops.value(QStringLiteral("variables")).toObject();
        QJsonObject map;
        for (int i = 0; i < uploads.size(); ++i)
            map.insert(QString::number(i), QJsonArray{QString(QStringLiteral("variables.") + uploads.at(i).variable)});
        // The upload variables are null in "operations" (they are replaced by the files).
        for (const auto &u : uploads) {
            const auto path = u.variable.split(QLatin1Char('.'));
            if (path.size() == 1) {
                vars.insert(path.first(), QJsonValue::Null);
            } else if (path.size() == 3) {
                auto arr = vars.value(path.at(0)).toArray();
                const int idx = path.at(1).toInt();
                auto item = arr.at(idx).toObject();
                item.insert(path.at(2), QJsonValue::Null);
                arr.replace(idx, item);
                vars.insert(path.at(0), arr);
            }
        }
        ops.insert(QStringLiteral("variables"), vars);
        auto *multi = new QHttpMultiPart(QHttpMultiPart::FormDataType);
        QHttpPart opsPart;
        opsPart.setHeader(QNetworkRequest::ContentDispositionHeader, QStringLiteral("form-data; name=\"operations\""));
        opsPart.setBody(QJsonDocument(ops).toJson(QJsonDocument::Compact));
        multi->append(opsPart);
        QHttpPart mapPart;
        mapPart.setHeader(QNetworkRequest::ContentDispositionHeader, QStringLiteral("form-data; name=\"map\""));
        mapPart.setBody(QJsonDocument(map).toJson(QJsonDocument::Compact));
        multi->append(mapPart);
        for (int i = 0; i < uploads.size(); ++i) {
            auto *file = new QFile(uploads.at(i).filePath, multi);
            if (!file->open(QIODevice::ReadOnly)) {
                delete multi;
                Response r;
                r.error.kind = ApiError::BadInput;
                r.error.code = QStringLiteral("file_unreadable");
                r.error.detail = uploads.at(i).filePath;
                finish(r);
                return;
            }
            QHttpPart part;
            const auto mime = uploads.at(i).mimeType.isEmpty() ? QMimeDatabase().mimeTypeForFile(uploads.at(i).filePath).name()
                                                               : uploads.at(i).mimeType;
            part.setHeader(QNetworkRequest::ContentTypeHeader, mime);
            part.setHeader(QNetworkRequest::ContentDispositionHeader,
                           QStringLiteral("form-data; name=\"%1\"; filename=\"%2\"").arg(i).arg(QFileInfo(*file).fileName().replace(QLatin1Char('"'), QLatin1Char('_'))));
            part.setBodyDevice(file);
            multi->append(part);
        }
        QNetworkRequest req(url);
        req.setRawHeader("Accept", "application/json");
        if (!token.isEmpty())
            req.setRawHeader("Authorization", "Bearer " + token.toUtf8());
        if (!sa.isEmpty())
            req.setRawHeader("X-Siteaccess", sa.toUtf8());
        auto *reply = m_nam->post(req, multi);
        multi->setParent(reply);
        if (progress)
            connect(reply, &QNetworkReply::uploadProgress, this, [progress](qint64 sent, qint64 total) { progress(sent, total); });
        connect(reply, &QNetworkReply::finished, this, [reply, finish] {
            reply->deleteLater();
            Response r;
            r.status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            r.body = reply->readAll();
            for (const auto &[k, v] : reply->rawHeaderPairs())
                r.headers.insert(k.toLower(), v);
            r.error = ApiError::fromHttp(r.status, r.body, r.header("x-request-id"), r.header("retry-after"));
            finish(r);
        });
    });
}

void ApiClient::putFile(const QUrl &url, const QHash<QByteArray, QByteArray> &headers, const QString &path, Callback done)
{
    auto *file = new QFile(path);
    if (!url.isValid() || !file->open(QIODevice::ReadOnly)) {
        delete file;
        Response r;
        r.error.kind = ApiError::BadInput;
        r.error.code = QStringLiteral("file_unreadable");
        done(r);
        return;
    }
    QNetworkRequest req(url);
    req.setTransferTimeout(120000);
    for (auto it = headers.begin(); it != headers.end(); ++it)
        req.setRawHeader(it.key(), it.value());
    auto *reply = m_nam->put(req, file);
    file->setParent(reply);
    connect(reply, &QNetworkReply::finished, this, [reply, done] {
        reply->deleteLater();
        Response r;
        r.status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        r.body = reply->readAll();
        r.error = ApiError::fromHttp(r.status, r.body, reply->rawHeader("X-Request-Id"), reply->rawHeader("Retry-After"));
        done(r);
    });
}

QString ApiClient::document(const QString &operationName)
{
    static const QHash<QString, QString> documents = [] {
        QHash<QString, QString> out;
        const auto files = QDir(QStringLiteral(":/graphql")).entryInfoList({QStringLiteral("*.graphql")}, QDir::Files);
        static const QRegularExpression head(QStringLiteral("^(query|mutation|subscription)\\s+([A-Za-z_][A-Za-z0-9_]*)"));
        for (const auto &fi : files) {
            QFile f(fi.absoluteFilePath());
            if (!f.open(QIODevice::ReadOnly))
                continue;
            QString current, text;
            const auto flush = [&] {
                if (!current.isEmpty())
                    out.insert(current, text.trimmed());
                current.clear();
                text.clear();
            };
            for (const auto &line : QString::fromUtf8(f.readAll()).split(QLatin1Char('\n'))) {
                const auto m = head.match(line);
                if (m.hasMatch()) {
                    flush();
                    current = m.captured(2);
                }
                if (!current.isEmpty() && !line.trimmed().startsWith(QLatin1Char('#')))
                    text += line + QLatin1Char('\n');
            }
            flush();
        }
        return out;
    }();
    return documents.value(operationName);
}

} // namespace Exp
