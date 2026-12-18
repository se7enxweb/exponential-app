// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "oauth.h"
#include "pkce.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUrlQuery>

namespace Exp::OAuth {

QByteArray TokenSet::toJson() const
{
    QJsonObject o{{QStringLiteral("accessToken"), accessToken},
                  {QStringLiteral("refreshToken"), refreshToken},
                  {QStringLiteral("expiresAt"), expiresAt.isValid() ? expiresAt.toString(Qt::ISODate) : QString()},
                  {QStringLiteral("apiKey"), isApiKey},
                  {QStringLiteral("sessionId"), sessionId},
                  {QStringLiteral("tokenEndpoint"), tokenEndpoint}};
    return QJsonDocument(o).toJson(QJsonDocument::Compact);
}

TokenSet TokenSet::fromJson(const QByteArray &json)
{
    const auto o = QJsonDocument::fromJson(json).object();
    TokenSet t;
    t.accessToken = o.value(QStringLiteral("accessToken")).toString();
    t.refreshToken = o.value(QStringLiteral("refreshToken")).toString();
    const auto exp = o.value(QStringLiteral("expiresAt")).toString();
    if (!exp.isEmpty())
        t.expiresAt = QDateTime::fromString(exp, Qt::ISODate);
    t.isApiKey = o.value(QStringLiteral("apiKey")).toBool();
    t.sessionId = o.value(QStringLiteral("sessionId")).toString();
    t.tokenEndpoint = o.value(QStringLiteral("tokenEndpoint")).toString();
    return t;
}

ServerMetadata ServerMetadata::defaults(const QString &baseUrl)
{
    ServerMetadata m;
    m.issuer = baseUrl;
    m.authorizationEndpoint = baseUrl + QStringLiteral("/oauth/authorize");
    m.tokenEndpoint = baseUrl + QStringLiteral("/api/auth/v1/oauth/token");
    return m;
}

ServerMetadata ServerMetadata::fromJson(const QByteArray &json, const QString &baseUrl)
{
    auto m = defaults(baseUrl);
    const auto o = QJsonDocument::fromJson(json).object();
    const auto auth = o.value(QStringLiteral("authorization_endpoint")).toString();
    const auto token = o.value(QStringLiteral("token_endpoint")).toString();
    // Only https endpoints (http only on the loopback of a test site) are taken from the document.
    const auto acceptable = [](const QString &u) {
        const QUrl url(u);
        return url.isValid() && (url.scheme() == QStringLiteral("https")
                                 || (url.scheme() == QStringLiteral("http") && (url.host() == QStringLiteral("127.0.0.1") || url.host() == QStringLiteral("::1"))));
    };
    if (auth.isEmpty() || token.isEmpty() || !acceptable(auth) || !acceptable(token))
        return m;
    m.found = true;
    m.issuer = o.value(QStringLiteral("issuer")).toString(baseUrl);
    m.authorizationEndpoint = auth;
    m.tokenEndpoint = token;
    const auto methods = o.value(QStringLiteral("code_challenge_methods_supported")).toArray();
    m.s256 = methods.isEmpty() || methods.contains(QStringLiteral("S256"));
    m.loopbackAnyPort = o.value(QStringLiteral("exp_loopback_redirect_any_port")).toBool();
    m.refreshTokenRotation = o.value(QStringLiteral("exp_refresh_token_rotation")).toBool();
    return m;
}

QList<QUrl> metadataUrls(const QString &baseUrl)
{
    // The document lives at the root of the host (RFC 8414); a site below a path also serves the REST copy.
    const QUrl base(baseUrl);
    QUrl root = base;
    root.setPath(QStringLiteral("/.well-known/oauth-authorization-server"));
    return {root, QUrl(baseUrl + QStringLiteral("/api/auth/v1/oauth/metadata"))};
}

QString loopbackRedirect(quint16 port)
{
    return QStringLiteral("http://127.0.0.1:%1/oauth/callback").arg(port);
}

QUrl authorizeUrl(const Pending &p)
{
    QUrl url(p.authorizationEndpoint.isEmpty() ? p.baseUrl + QStringLiteral("/oauth/authorize") : p.authorizationEndpoint);
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("response_type"), QStringLiteral("code"));
    q.addQueryItem(QStringLiteral("client_id"), p.clientId);
    q.addQueryItem(QStringLiteral("redirect_uri"), p.redirectUri);
    q.addQueryItem(QStringLiteral("state"), p.state);
    q.addQueryItem(QStringLiteral("code_challenge"), Pkce::challengeS256(p.verifier));
    q.addQueryItem(QStringLiteral("code_challenge_method"), QStringLiteral("S256"));
    // Always sent, empty when the app asks for no scope: kernels with the consent loop bug keep showing the consent
    // page for an authorize request without a scope parameter instead of answering with the code.
    q.addQueryItem(QStringLiteral("scope"), QString());
    // Encode every reserved character of the values (the redirect URI contains ':' and '/').
    QString query;
    for (const auto &[k, v] : q.queryItems(QUrl::FullyDecoded)) {
        if (!query.isEmpty())
            query += QLatin1Char('&');
        query += k + QLatin1Char('=') + QString::fromLatin1(QUrl::toPercentEncoding(v));
    }
    url.setQuery(query, QUrl::StrictMode);
    return url;
}

std::optional<Callback> parseCallback(const QUrl &url)
{
    if (!url.path().endsWith(QStringLiteral("/oauth/callback")))
        return std::nullopt;
    const QUrlQuery q(url);
    Callback c;
    c.code = q.queryItemValue(QStringLiteral("code"), QUrl::FullyDecoded);
    c.state = q.queryItemValue(QStringLiteral("state"), QUrl::FullyDecoded);
    c.error = q.queryItemValue(QStringLiteral("error"), QUrl::FullyDecoded);
    c.errorDescription = q.queryItemValue(QStringLiteral("error_description"), QUrl::FullyDecoded);
    if (c.code.isEmpty() && c.error.isEmpty())
        c.error = QStringLiteral("invalid_request");
    return c;
}

QUrl tokenEndpoint(const QString &baseUrl)
{
    return QUrl(baseUrl + QStringLiteral("/api/auth/v1/oauth/token"));
}

static QByteArray form(const QList<QPair<QString, QString>> &items)
{
    QByteArray out;
    for (const auto &[k, v] : items) {
        if (!out.isEmpty())
            out += '&';
        out += QUrl::toPercentEncoding(k) + '=' + QUrl::toPercentEncoding(v);
    }
    return out;
}

QByteArray authorizationCodeBody(const Pending &p, const QString &code)
{
    return form({{QStringLiteral("grant_type"), QStringLiteral("authorization_code")},
                 {QStringLiteral("client_id"), p.clientId},
                 {QStringLiteral("code"), code},
                 {QStringLiteral("redirect_uri"), p.redirectUri},
                 {QStringLiteral("code_verifier"), p.verifier}});
}

QByteArray refreshBody(const QString &clientId, const QString &refreshToken)
{
    return form({{QStringLiteral("grant_type"), QStringLiteral("refresh_token")},
                 {QStringLiteral("refresh_token"), refreshToken},
                 {QStringLiteral("client_id"), clientId}});
}

TokenAnswer parseTokenAnswer(int httpStatus, const QByteArray &body, const QDateTime &now)
{
    TokenAnswer a;
    const auto o = QJsonDocument::fromJson(body).object();
    if (httpStatus < 200 || httpStatus >= 300 || o.contains(QStringLiteral("error"))) {
        a.error = o.value(QStringLiteral("error")).toString(httpStatus ? QStringLiteral("server_error") : QStringLiteral("network"));
        a.errorDescription = o.value(QStringLiteral("error_description")).toString();
        return a;
    }
    a.tokens.accessToken = o.value(QStringLiteral("access_token")).toString();
    a.tokens.refreshToken = o.value(QStringLiteral("refresh_token")).toString();
    const auto expiresIn = o.value(QStringLiteral("expires_in")).toVariant().toLongLong();
    if (expiresIn > 0)
        a.tokens.expiresAt = now.addSecs(expiresIn);
    if (a.tokens.accessToken.isEmpty())
        a.error = QStringLiteral("invalid_response");
    return a;
}

} // namespace Exp::OAuth
