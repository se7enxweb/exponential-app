// SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QByteArray>
#include <QJsonArray>
#include <QString>
#include <QVariantMap>

namespace Exp {

/** docs/spec.md section 15: one error mapping for every transport (REST problem, OAuth error, GraphQL error). */
struct ApiError {
    enum Kind {
        None,
        Network,      // no answer: retry banner
        Unauthorized, // 401 invalid_token/expired_token: refresh once, then sign in again
        Forbidden,    // 403 / FORBIDDEN
        NotFound,     // 404 / NOT_FOUND
        RateLimited,  // 429 / RATE_LIMITED, wait Retry-After
        BadInput,     // 400 / BAD_USER_INPUT, shown at the field
        Conflict,     // 409 / CONFLICT, merge dialog
        Disabled,     // DISABLED: the feature is switched off on this site
        Server,       // 5xx / INTERNAL, with the request id to copy
        Unknown,
    };
    Kind kind = None;
    int httpStatus = 0;
    QString code;      // expired_token, BAD_USER_INPUT, not_found ...
    QString detail;    // the server's text, never shown without the localized message
    QString field;     // BAD_USER_INPUT: the field identifier, when the server names one
    QString requestId; // X-Request-Id or problem.requestId
    int retryAfter = 0; // seconds

    bool isError() const { return kind != None; }
    QString kindName() const;
    QVariantMap toVariant() const;

    /** From an HTTP answer (status 0 = no answer). */
    static ApiError fromHttp(int status, const QByteArray &body, const QByteArray &requestIdHeader = {},
                             const QByteArray &retryAfterHeader = {});
    /** From the "errors" array of a GraphQL answer (the first error decides the kind). */
    static ApiError fromGraphQL(const QJsonArray &errors, const QByteArray &requestIdHeader = {});
};

} // namespace Exp
