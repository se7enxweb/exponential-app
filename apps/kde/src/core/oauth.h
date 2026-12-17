// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QByteArray>
#include <QDateTime>
#include <QString>
#include <QUrl>
#include <optional>

namespace Exp::OAuth {

/** What the app keeps of a sign-in (docs/spec.md 5.3 Session), stored only in the secret store. */
struct TokenSet {
    QString accessToken;
    QString refreshToken;
    QDateTime expiresAt; // UTC; invalid = no expiry known
    bool isApiKey = false; // a personal API key (expk_...) instead of an OAuth token
    QString sessionId;     // random id of this sign-in on this device, kept across refreshes (cache key owner)
    QString tokenEndpoint; // the token end point of the discovery document (empty: the default address)

    bool isValid() const { return !accessToken.isEmpty(); }
    /** Refresh 60 s before the expiry (spec 6, step 5). */
    bool needsRefresh(const QDateTime &now = QDateTime::currentDateTimeUtc()) const
    {
        return !isApiKey && expiresAt.isValid() && now.secsTo(expiresAt) <= 60;
    }
    QByteArray toJson() const;
    static TokenSet fromJson(const QByteArray &json);
};

/** One pending authorization: what has to be checked when the redirect comes back. */
struct Pending {
    QString siteId;
    QString baseUrl;
    QString clientId;
    QString redirectUri;
    QString state;
    QString verifier;
    QString authorizationEndpoint; // from the metadata; empty = {baseUrl}/oauth/authorize
    QString tokenEndpoint;         // from the metadata; empty = {baseUrl}/api/auth/v1/oauth/token
};

/** RFC 8414 authorization server metadata (kernel guide oauth-for-apps.md, "Discovery"). */
struct ServerMetadata {
    QString issuer;
    QString authorizationEndpoint;
    QString tokenEndpoint;
    bool s256 = true;
    bool loopbackAnyPort = false;     // exp_loopback_redirect_any_port
    bool refreshTokenRotation = false; // exp_refresh_token_rotation
    bool found = false;               // false: the site has no metadata document (defaults apply)
    static ServerMetadata fromJson(const QByteArray &json, const QString &baseUrl);
    static ServerMetadata defaults(const QString &baseUrl);
};
/** Where to ask: the well-known address first, then the REST copy of the document. */
QList<QUrl> metadataUrls(const QString &baseUrl);
/** The loopback redirect for a port (RFC 8252 7.3): http://127.0.0.1:<port>/oauth/callback */
QString loopbackRedirect(quint16 port);

QUrl authorizeUrl(const Pending &p);

struct Callback {
    QString code;
    QString state;
    QString error;            // error=... of the redirect (access_denied, invalid_request ...)
    QString errorDescription;
};
/** Parses {scheme}:/oauth/callback?code=..&state=.. (or the loopback URL); nothing when it is no callback. */
std::optional<Callback> parseCallback(const QUrl &url);

QUrl tokenEndpoint(const QString &baseUrl);
QByteArray authorizationCodeBody(const Pending &p, const QString &code);
QByteArray refreshBody(const QString &clientId, const QString &refreshToken);

struct TokenAnswer {
    TokenSet tokens;
    QString error;            // invalid_grant ...
    QString errorDescription;
};
TokenAnswer parseTokenAnswer(int httpStatus, const QByteArray &body, const QDateTime &now = QDateTime::currentDateTimeUtc());

} // namespace Exp::OAuth
