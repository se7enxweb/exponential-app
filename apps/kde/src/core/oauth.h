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
};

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
