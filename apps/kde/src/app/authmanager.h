// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include "core/oauth.h"

#include <QHash>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QTimer>
#include <functional>

class QTcpServer;

namespace Exp {

class SecretStore;
class SiteManager;

/**
 * Sign-in of docs/spec.md section 6: OAuth 2 authorization code with PKCE S256 through the system browser
 * (xdg-desktop-portal OpenURI inside Flatpak and Snap), the redirect back to {urlScheme}:/oauth/callback (D-Bus
 * activation of the running instance) or, per site, to the fixed loopback http://127.0.0.1:47913/oauth/callback.
 * Tokens are kept in the secret store only and refreshed 60 s before expiry or once after a 401.
 */
class AuthManager : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool signedIn READ signedIn NOTIFY stateChanged)
    Q_PROPERTY(bool usesApiKey READ usesApiKey NOTIFY stateChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY stateChanged)
    Q_PROPERTY(bool waitingForBrowser READ waitingForBrowser NOTIFY stateChanged)
    Q_PROPERTY(QString redirectUri READ redirectUri NOTIFY stateChanged)

public:
    AuthManager(SiteManager *sites, SecretStore *secrets, QNetworkAccessManager *nam, const QString &urlScheme,
                QObject *parent = nullptr);
    ~AuthManager() override;

    bool signedIn() const;
    bool usesApiKey() const;
    bool busy() const { return m_busy || m_discovering; }
    bool waitingForBrowser() const { return !m_pending.isEmpty(); }
    QString redirectUri() const;

    /** Starts the browser sign-in for the current site. */
    Q_INVOKABLE void signIn();
    Q_INVOKABLE void cancelSignIn();
    /** A personal API key (expk_...) as the credential of the current site (spec 6, advanced). */
    Q_INVOKABLE void useApiKey(const QString &key);
    Q_INVOKABLE void signOut();
    /** A redirect that reached the app (D-Bus activation, command line or loopback); true when it was one. */
    Q_INVOKABLE bool handleCallback(const QUrl &url);

    /** The token of a site, refreshed first when it is about to expire; empty when not signed in. */
    void withToken(const QString &siteId, std::function<void(const QString &token)> done);
    /** After a 401: refresh once; done(newToken) or done("") when signed out by it. */
    void handleUnauthorized(const QString &siteId, std::function<void(const QString &token)> done);
    bool hasSession(const QString &siteId) const;
    /** The user id the cache keys use: the site's session identity, "anonymous" without one. */
    QString cacheUser(const QString &siteId) const;

    /** Opens the authorize page; the system browser through the portal (replaced in tests). */
    std::function<bool(const QUrl &)> openBrowser;

    /** For the account set: revokes the server session before the local sign-out (set by the repository). */
    std::function<void(const QString &siteId, std::function<void()> done)> revokeServerSession;

Q_SIGNALS:
    void stateChanged();
    void signedInTo(const QString &siteId);
    void signedOutOf(const QString &siteId);
    /** kind: denied, stateMismatch, exchangeFailed, browserFailed, storeFailed, loopbackBusy; detail from the server */
    void signInFailed(const QString &kind, const QString &detail);

private:
    void loadSession(const QString &siteId);
    void storeSession(const QString &siteId, const OAuth::TokenSet &t, std::function<void(bool)> done = {});
    void refresh(const QString &siteId, std::function<void(const QString &)> done);
    void scheduleRefresh();
    void stopLoopback();
    void exchange(const OAuth::Pending &p, const QString &code);
    /** The site's RFC 8414 metadata (cached per site; defaults when it publishes none). */
    void discover(const QString &siteId, std::function<void(const OAuth::ServerMetadata &)> done);
    void continueSignIn(const OAuth::ServerMetadata &meta);
    bool startLoopback(quint16 port);

    SiteManager *m_sites;
    SecretStore *m_secrets;
    QNetworkAccessManager *m_nam;
    QString m_scheme;
    QHash<QString, OAuth::TokenSet> m_sessions; // site id -> tokens (memory only)
    QHash<QString, bool> m_loaded;
    QSet<QString> m_loading;
    QHash<QString, QList<std::function<void(const QString &)>>> m_refreshWaiters;
    QHash<QString, std::function<void(const QString &)>> m_loadWaiters;
    QHash<QString, OAuth::Pending> m_pending; // state -> pending authorization
    QHash<QString, OAuth::ServerMetadata> m_metadata; // site id -> discovery document
    bool m_discovering = false;
    QPointer<QTcpServer> m_loopback;
    QTimer m_refreshTimer;
    bool m_busy = false;
};

} // namespace Exp
