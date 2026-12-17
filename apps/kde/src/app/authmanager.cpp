// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "authmanager.h"
#include "secretstore.h"
#include "sitemanager.h"
#include "core/appconfig.h"
#include "core/pkce.h"

#include <KLocalizedString>
#include <QUuid>
#include <QDesktopServices>
#include <QNetworkReply>
#include <QTcpServer>
#include <QTcpSocket>

namespace Exp {

AuthManager::AuthManager(SiteManager *sites, SecretStore *secrets, QNetworkAccessManager *nam, const QString &urlScheme,
                         QObject *parent)
    : QObject(parent)
    , m_sites(sites)
    , m_secrets(secrets)
    , m_nam(nam)
    , m_scheme(urlScheme)
{
    openBrowser = [](const QUrl &url) { return QDesktopServices::openUrl(url); };
    m_refreshTimer.setSingleShot(true);
    connect(&m_refreshTimer, &QTimer::timeout, this, [this] {
        const auto id = m_sites->currentSiteId();
        if (hasSession(id) && m_sessions.value(id).needsRefresh())
            refresh(id, [](const QString &) {});
    });
    connect(m_sites, &SiteManager::currentSiteChanged, this, [this] {
        loadSession(m_sites->currentSiteId());
        Q_EMIT stateChanged();
    });
    connect(m_sites, &SiteManager::siteRemoved, this, [this](const QString &id) {
        m_sessions.remove(id);
        m_secrets->remove(SecretStore::tokenKey(id));
    });
    loadSession(m_sites->currentSiteId());
}

AuthManager::~AuthManager()
{
    stopLoopback();
}

bool AuthManager::signedIn() const
{
    return hasSession(m_sites->currentSiteId());
}

bool AuthManager::usesApiKey() const
{
    return m_sessions.value(m_sites->currentSiteId()).isApiKey;
}

bool AuthManager::hasSession(const QString &siteId) const
{
    return m_sessions.value(siteId).isValid();
}

QString AuthManager::cacheUser(const QString &siteId) const
{
    const auto t = m_sessions.value(siteId);
    if (!t.isValid())
        return QStringLiteral("anonymous");
    // A random id of the sign-in, kept across refreshes: no token (not even a hash of one) ends up in a cache key.
    return QStringLiteral("s-") + t.sessionId;
}

QString AuthManager::redirectUri() const
{
    const auto *s = m_sites->current();
    if (!s || !s->loopbackRedirect)
        return m_scheme + QStringLiteral(":/oauth/callback");
    if (m_loopback)
        return OAuth::loopbackRedirect(m_loopback->serverPort());
    const auto meta = m_metadata.value(s->id);
    return meta.loopbackAnyPort ? QStringLiteral("http://127.0.0.1/oauth/callback") : AppConfig::loopbackRedirectUri();
}

void AuthManager::loadSession(const QString &siteId)
{
    if (siteId.isEmpty() || m_loaded.value(siteId) || m_loading.contains(siteId))
        return;
    m_loading.insert(siteId);
    m_secrets->read(SecretStore::tokenKey(siteId), [this, siteId](bool ok, const QByteArray &secret) {
        // Loaded only now: a request asked before the wallet answered waits for it instead of going out anonymously.
        m_loading.remove(siteId);
        m_loaded.insert(siteId, true);
        if (ok && !secret.isEmpty() && !m_sessions.contains(siteId)) {
            m_sessions.insert(siteId, OAuth::TokenSet::fromJson(secret));
            if (siteId == m_sites->currentSiteId())
                Q_EMIT stateChanged();
            Q_EMIT signedInTo(siteId);
            scheduleRefresh();
        }
        if (auto waiter = m_loadWaiters.take(siteId))
            waiter(m_sessions.value(siteId).accessToken);
    });
}

void AuthManager::storeSession(const QString &siteId, const OAuth::TokenSet &t, std::function<void(bool)> done)
{
    m_sessions.insert(siteId, t);
    m_secrets->write(SecretStore::tokenKey(siteId), t.toJson(), [done](bool ok) {
        if (done)
            done(ok);
    });
    scheduleRefresh();
}

void AuthManager::scheduleRefresh()
{
    const auto t = m_sessions.value(m_sites->currentSiteId());
    if (!t.isValid() || t.isApiKey || !t.expiresAt.isValid()) {
        m_refreshTimer.stop();
        return;
    }
    const auto ms = QDateTime::currentDateTimeUtc().msecsTo(t.expiresAt) - 60000;
    m_refreshTimer.start(int(qBound<qint64>(1000, ms, 24LL * 3600 * 1000)));
}

void AuthManager::signIn()
{
    const auto *site = m_sites->current();
    if (!site || m_discovering)
        return;
    // The end points come from the site's discovery document (kernel guide oauth-for-apps.md, "Discovery").
    m_discovering = true;
    Q_EMIT stateChanged();
    discover(site->id, [this](const OAuth::ServerMetadata &meta) {
        m_discovering = false;
        continueSignIn(meta);
    });
}

void AuthManager::discover(const QString &siteId, std::function<void(const OAuth::ServerMetadata &)> done)
{
    const auto *site = m_sites->site(siteId);
    if (!site) {
        done(OAuth::ServerMetadata{});
        return;
    }
    if (m_metadata.contains(siteId)) {
        done(m_metadata.value(siteId));
        return;
    }
    const auto baseUrl = site->baseUrl;
    auto urls = std::make_shared<QList<QUrl>>(OAuth::metadataUrls(baseUrl));
    auto next = std::make_shared<std::function<void()>>();
    *next = [this, siteId, baseUrl, urls, next, done]() {
        if (urls->isEmpty()) {
            const auto meta = OAuth::ServerMetadata::defaults(baseUrl); // an older site: the fixed addresses
            m_metadata.insert(siteId, meta);
            done(meta);
            return;
        }
        QNetworkRequest req(urls->takeFirst());
        req.setRawHeader("Accept", "application/json");
        req.setTransferTimeout(10000);
        auto *reply = m_nam->get(req);
        connect(reply, &QNetworkReply::finished, this, [this, reply, siteId, baseUrl, next, done] {
            reply->deleteLater();
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const auto meta = status == 200 ? OAuth::ServerMetadata::fromJson(reply->readAll(), baseUrl) : OAuth::ServerMetadata{};
            if (meta.found) {
                m_metadata.insert(siteId, meta);
                done(meta);
                return;
            }
            if (status == 0) { // offline: try the defaults without caching them
                done(OAuth::ServerMetadata::defaults(baseUrl));
                return;
            }
            (*next)();
        });
    };
    (*next)();
}

void AuthManager::continueSignIn(const OAuth::ServerMetadata &meta)
{
    const auto *site = m_sites->current();
    if (!site)
        return;
    OAuth::Pending p;
    p.siteId = site->id;
    p.baseUrl = site->baseUrl;
    p.clientId = site->clientId.isEmpty() ? QStringLiteral("exponential-app") : site->clientId;
    p.state = Pkce::generateState();
    p.verifier = Pkce::generateVerifier(64);
    p.authorizationEndpoint = meta.authorizationEndpoint;
    p.tokenEndpoint = meta.tokenEndpoint;
    if (site->loopbackRedirect) {
        // RFC 8252 7.3: a port the system gives us when the site matches loopback redirects on any port, else the
        // fixed port of older sites (one exact redirect URI per client).
        const quint16 port = meta.loopbackAnyPort ? 0 : AppConfig::LoopbackPort;
        if (!startLoopback(port)) {
            Q_EMIT signInFailed(QStringLiteral("loopbackBusy"), QString::number(AppConfig::LoopbackPort));
            Q_EMIT stateChanged();
            return;
        }
        p.redirectUri = OAuth::loopbackRedirect(m_loopback->serverPort());
    } else {
        p.redirectUri = m_scheme + QStringLiteral(":/oauth/callback");
    }
    m_pending.clear(); // one sign-in at a time
    m_pending.insert(p.state, p);
    if (!openBrowser(OAuth::authorizeUrl(p))) {
        m_pending.clear();
        stopLoopback();
        Q_EMIT signInFailed(QStringLiteral("browserFailed"), QString());
    }
    Q_EMIT stateChanged();
}

void AuthManager::cancelSignIn()
{
    m_pending.clear();
    stopLoopback();
    Q_EMIT stateChanged();
}

bool AuthManager::handleCallback(const QUrl &url)
{
    const auto cb = OAuth::parseCallback(url);
    if (!cb)
        return false;
    const auto it = m_pending.constFind(cb->state);
    if (it == m_pending.constEnd()) {
        // A redirect with a state the app did not send: abort (spec 6, step 2).
        Q_EMIT signInFailed(QStringLiteral("stateMismatch"), QString());
        return true;
    }
    const auto pending = *it;
    m_pending.clear();
    stopLoopback();
    if (!cb->error.isEmpty()) {
        Q_EMIT stateChanged();
        Q_EMIT signInFailed(cb->error == QStringLiteral("access_denied") ? QStringLiteral("denied") : QStringLiteral("exchangeFailed"),
                            cb->errorDescription.isEmpty() ? cb->error : cb->errorDescription);
        return true;
    }
    exchange(pending, cb->code);
    return true;
}

void AuthManager::exchange(const OAuth::Pending &p, const QString &code)
{
    m_busy = true;
    Q_EMIT stateChanged();
    QNetworkRequest req(p.tokenEndpoint.isEmpty() ? OAuth::tokenEndpoint(p.baseUrl) : QUrl(p.tokenEndpoint));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/x-www-form-urlencoded"));
    req.setRawHeader("Accept", "application/json");
    req.setTransferTimeout(20000);
    auto *reply = m_nam->post(req, OAuth::authorizationCodeBody(p, code));
    connect(reply, &QNetworkReply::finished, this, [this, reply, p] {
        reply->deleteLater();
        const auto answer = OAuth::parseTokenAnswer(reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(), reply->readAll());
        if (!answer.error.isEmpty()) {
            m_busy = false;
            Q_EMIT stateChanged();
            Q_EMIT signInFailed(QStringLiteral("exchangeFailed"), answer.errorDescription.isEmpty() ? answer.error : answer.errorDescription);
            return;
        }
        auto tokens = answer.tokens;
        tokens.sessionId = QUuid::createUuid().toString(QUuid::WithoutBraces);
        tokens.tokenEndpoint = p.tokenEndpoint;
        storeSession(p.siteId, tokens, [this, siteId = p.siteId](bool ok) {
            m_busy = false;
            Q_EMIT stateChanged();
            if (!ok)
                Q_EMIT signInFailed(QStringLiteral("storeFailed"), QString());
            Q_EMIT signedInTo(siteId);
        });
    });
}

void AuthManager::useApiKey(const QString &key)
{
    const auto id = m_sites->currentSiteId();
    const auto k = key.trimmed();
    if (id.isEmpty() || k.isEmpty())
        return;
    OAuth::TokenSet t;
    t.accessToken = k;
    t.isApiKey = true;
    t.sessionId = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m_busy = true;
    Q_EMIT stateChanged();
    storeSession(id, t, [this, id](bool ok) {
        m_busy = false;
        Q_EMIT stateChanged();
        if (!ok)
            Q_EMIT signInFailed(QStringLiteral("storeFailed"), QString());
        Q_EMIT signedInTo(id);
    });
}

void AuthManager::signOut()
{
    const auto id = m_sites->currentSiteId();
    if (!hasSession(id))
        return;
    auto finish = [this, id] {
        m_sessions.remove(id);
        m_secrets->remove(SecretStore::tokenKey(id));
        m_refreshTimer.stop();
        Q_EMIT stateChanged();
        Q_EMIT signedOutOf(id);
    };
    if (revokeServerSession && !m_sessions.value(id).isApiKey)
        revokeServerSession(id, finish);
    else
        finish();
}

void AuthManager::withToken(const QString &siteId, std::function<void(const QString &)> done)
{
    if (!m_loaded.value(siteId)) {
        // The secret store answers asynchronously; the first request of a site waits for it.
        auto previous = m_loadWaiters.take(siteId);
        m_loadWaiters.insert(siteId, [this, siteId, done, previous](const QString &) {
            if (previous)
                previous(QString());
            withToken(siteId, done);
        });
        loadSession(siteId);
        return;
    }
    const auto t = m_sessions.value(siteId);
    if (!t.isValid()) {
        done(QString());
        return;
    }
    if (t.needsRefresh()) {
        refresh(siteId, done);
        return;
    }
    done(t.accessToken);
}

void AuthManager::handleUnauthorized(const QString &siteId, std::function<void(const QString &)> done)
{
    const auto t = m_sessions.value(siteId);
    if (!t.isValid() || t.isApiKey || t.refreshToken.isEmpty()) {
        if (t.isValid() && t.isApiKey) {
            // A revoked or expired key: signed out of the site, Reader stays anonymous.
            m_sessions.remove(siteId);
            m_secrets->remove(SecretStore::tokenKey(siteId));
            Q_EMIT stateChanged();
            Q_EMIT signedOutOf(siteId);
        }
        done(QString());
        return;
    }
    refresh(siteId, done);
}

void AuthManager::refresh(const QString &siteId, std::function<void(const QString &)> done)
{
    auto &waiters = m_refreshWaiters[siteId];
    waiters.append(done);
    if (waiters.size() > 1)
        return; // a refresh is already running
    const auto *site = m_sites->site(siteId);
    const auto t = m_sessions.value(siteId);
    if (!site || t.refreshToken.isEmpty()) {
        for (const auto &w : m_refreshWaiters.take(siteId))
            w(QString());
        return;
    }
    QNetworkRequest req(t.tokenEndpoint.isEmpty() ? OAuth::tokenEndpoint(site->baseUrl) : QUrl(t.tokenEndpoint));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/x-www-form-urlencoded"));
    req.setRawHeader("Accept", "application/json");
    req.setTransferTimeout(20000);
    auto *reply = m_nam->post(req, OAuth::refreshBody(site->clientId, t.refreshToken));
    connect(reply, &QNetworkReply::finished, this, [this, reply, siteId] {
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const auto answer = OAuth::parseTokenAnswer(status, reply->readAll());
        QString token;
        if (answer.error.isEmpty()) {
            auto tokens = answer.tokens;
            if (tokens.refreshToken.isEmpty())
                tokens.refreshToken = m_sessions.value(siteId).refreshToken;
            tokens.sessionId = m_sessions.value(siteId).sessionId;
            tokens.tokenEndpoint = m_sessions.value(siteId).tokenEndpoint;
            storeSession(siteId, tokens);
            token = tokens.accessToken;
        } else if (status != 0) {
            // A failed refresh signs the site out; Reader keeps working anonymously (spec 6, step 5). A refresh token
            // that was used before revokes the whole sign-in on the server (rotation with reuse detection).
            m_sessions.remove(siteId);
            m_secrets->remove(SecretStore::tokenKey(siteId));
            Q_EMIT stateChanged();
            Q_EMIT signedOutOf(siteId);
            if (answer.error == QStringLiteral("invalid_grant") && answer.errorDescription.contains(QStringLiteral("already used")))
                Q_EMIT signInFailed(QStringLiteral("revoked"), answer.errorDescription);
        } else {
            token = m_sessions.value(siteId).accessToken; // offline: keep the session, try later
        }
        for (const auto &w : m_refreshWaiters.take(siteId))
            w(token);
    });
}

bool AuthManager::startLoopback(quint16 port)
{
    stopLoopback();
    auto *server = new QTcpServer(this);
    if (!server->listen(QHostAddress::LocalHost, port)) {
        delete server;
        return false;
    }
    m_loopback = server;
    connect(server, &QTcpServer::newConnection, this, [this, server] {
        while (auto *socket = server->nextPendingConnection()) {
            socket->setParent(this); // the server goes as soon as the callback is handled; the answer must still be sent
            connect(socket, &QTcpSocket::readyRead, socket, [this, socket] {
                const auto request = socket->readAll();
                const auto line = request.left(request.indexOf("\r\n"));
                const auto parts = line.split(' ');
                if (parts.size() < 2 || parts.at(0) != "GET") {
                    socket->write("HTTP/1.1 405 Method Not Allowed\r\nConnection: close\r\nContent-Length: 0\r\n\r\n");
                    socket->disconnectFromHost();
                    return;
                }
                const QUrl url(QStringLiteral("http://127.0.0.1") + QString::fromLatin1(parts.at(1)));
                const bool handled = url.path() == QStringLiteral("/oauth/callback") && handleCallback(url);
                const QString title = handled ? i18nc("@title browser page after sign-in", "Signed in")
                                              : i18nc("@title browser page", "Not found");
                const QString text = handled ? i18nc("@info browser page after sign-in", "You can close this browser tab and return to the app.")
                                             : QString();
                const QByteArray body = QStringLiteral("<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>%1</title></head>"
                                                       "<body style=\"font-family:system-ui,sans-serif;max-width:32em;margin:4em auto\">"
                                                       "<h1>%1</h1><p>%2</p></body></html>")
                                            .arg(title.toHtmlEscaped(), text.toHtmlEscaped())
                                            .toUtf8();
                socket->write((handled ? QByteArray("HTTP/1.1 200 OK\r\n") : QByteArray("HTTP/1.1 404 Not Found\r\n"))
                              + "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nConnection: close\r\n"
                              + "Content-Length: " + QByteArray::number(body.size()) + "\r\n\r\n" + body);
                socket->disconnectFromHost();
            });
            connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
        }
    });
    return true;
}

void AuthManager::stopLoopback()
{
    if (m_loopback) {
        m_loopback->close();
        m_loopback->deleteLater();
        m_loopback = nullptr;
    }
}

} // namespace Exp
