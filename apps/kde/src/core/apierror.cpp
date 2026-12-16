// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#include "apierror.h"

#include <QJsonDocument>
#include <QJsonObject>

namespace Exp {

namespace {

ApiError::Kind kindForCode(const QString &code)
{
    const auto c = code.toUpper();
    if (c == QStringLiteral("UNAUTHENTICATED") || c == QStringLiteral("INVALID_TOKEN") || c == QStringLiteral("EXPIRED_TOKEN"))
        return ApiError::Unauthorized;
    if (c == QStringLiteral("FORBIDDEN") || c == QStringLiteral("ACCESS_DENIED"))
        return ApiError::Forbidden;
    if (c == QStringLiteral("NOT_FOUND"))
        return ApiError::NotFound;
    if (c == QStringLiteral("RATE_LIMITED"))
        return ApiError::RateLimited;
    if (c == QStringLiteral("BAD_USER_INPUT") || c == QStringLiteral("INVALID_REQUEST") || c == QStringLiteral("GRAPHQL_VALIDATION_FAILED"))
        return ApiError::BadInput;
    if (c == QStringLiteral("CONFLICT"))
        return ApiError::Conflict;
    if (c == QStringLiteral("DISABLED"))
        return ApiError::Disabled;
    if (c == QStringLiteral("INTERNAL") || c == QStringLiteral("INTERNAL_SERVER_ERROR"))
        return ApiError::Server;
    return ApiError::Unknown;
}

} // namespace

QString ApiError::kindName() const
{
    static const char *names[] = {"none", "network", "unauthorized", "forbidden", "notFound", "rateLimited",
                                  "badInput", "conflict", "disabled", "server", "unknown"};
    return QString::fromLatin1(names[kind]);
}

QVariantMap ApiError::toVariant() const
{
    return {{QStringLiteral("kind"), kindName()},   {QStringLiteral("httpStatus"), httpStatus},
            {QStringLiteral("code"), code},         {QStringLiteral("detail"), detail},
            {QStringLiteral("field"), field},       {QStringLiteral("requestId"), requestId},
            {QStringLiteral("retryAfter"), retryAfter}};
}

ApiError ApiError::fromHttp(int status, const QByteArray &body, const QByteArray &requestIdHeader, const QByteArray &retryAfterHeader)
{
    ApiError e;
    e.httpStatus = status;
    e.requestId = QString::fromLatin1(requestIdHeader);
    if (status >= 200 && status < 400)
        return e;
    if (status == 0) {
        e.kind = Network;
        return e;
    }
    const auto o = QJsonDocument::fromJson(body).object();
    // RFC 9457 problem (code), or the OAuth error (error, error_description)
    e.code = o.value(QStringLiteral("code")).toString(o.value(QStringLiteral("error")).toString());
    e.detail = o.value(QStringLiteral("detail")).toString(o.value(QStringLiteral("error_description")).toString(
        o.value(QStringLiteral("title")).toString()));
    if (e.requestId.isEmpty())
        e.requestId = o.value(QStringLiteral("requestId")).toString();
    e.retryAfter = retryAfterHeader.trimmed().toInt();

    if (e.code.compare(QStringLiteral("DISABLED"), Qt::CaseInsensitive) == 0)
        e.kind = Disabled;
    else if (status == 401)
        e.kind = Unauthorized;
    else if (status == 403)
        e.kind = Forbidden;
    else if (status == 404)
        e.kind = NotFound;
    else if (status == 409 || status == 412)
        e.kind = Conflict;
    else if (status == 429)
        e.kind = RateLimited;
    else if (status == 400 || status == 422)
        e.kind = BadInput;
    else if (status >= 500)
        e.kind = Server;
    else
        e.kind = Unknown;
    return e;
}

ApiError ApiError::fromGraphQL(const QJsonArray &errors, const QByteArray &requestIdHeader)
{
    ApiError e;
    e.requestId = QString::fromLatin1(requestIdHeader);
    if (errors.isEmpty())
        return e;
    const auto first = errors.first().toObject();
    const auto ext = first.value(QStringLiteral("extensions")).toObject();
    e.code = ext.value(QStringLiteral("code")).toString();
    e.detail = first.value(QStringLiteral("message")).toString();
    e.field = ext.value(QStringLiteral("field")).toString();
    if (e.field.isEmpty()) {
        const auto fields = ext.value(QStringLiteral("fields")).toObject();
        if (!fields.isEmpty())
            e.field = fields.keys().first();
    }
    e.retryAfter = ext.value(QStringLiteral("retryAfter")).toInt();
    e.kind = e.code.isEmpty() ? Unknown : kindForCode(e.code);
    return e;
}

} // namespace Exp
