// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net;
using System.Net.Http.Headers;
using Exponential.Core.Json;

namespace Exponential.Core.Net;

/// <summary>The kinds of failure every screen shows, with the same meaning on every platform (spec section 15).</summary>
public enum AppErrorKind
{
    Offline,
    Unauthorized,
    Forbidden,
    NotFound,
    RateLimited,
    Disabled,
    BadInput,
    Conflict,
    Server,
    InvalidResponse,
    NotSupported,
}

/// <summary>An error of the site or the connection, mapped as spec section 15 says.</summary>
public sealed class AppException : Exception
{
    public AppErrorKind Kind { get; }
    public string? Field { get; }
    public string? RequestId { get; }
    public int? RetryAfterSeconds { get; }
    public int? Status { get; }

    public AppException(AppErrorKind kind, string? message = null, string? field = null, string? requestId = null,
        int? retryAfterSeconds = null, int? status = null, Exception? inner = null)
        : base(message ?? kind.ToString(), inner)
    {
        Kind = kind;
        Field = field;
        RequestId = requestId;
        RetryAfterSeconds = retryAfterSeconds;
        Status = status;
    }

    /// <summary>The detail the server sent (problem+json detail, GraphQL message), if any.</summary>
    public string? Detail => Message == Kind.ToString() ? null : Message;

    /// <summary>The message key of the shared catalog (l10n/app_*.arb).</summary>
    public string MessageKey => Kind switch
    {
        AppErrorKind.Offline => "errorNetwork",
        AppErrorKind.Unauthorized => "errorUnauthorized",
        AppErrorKind.Forbidden => "errorForbidden",
        AppErrorKind.NotFound => "errorNotFound",
        AppErrorKind.RateLimited => "errorRateLimited",
        AppErrorKind.Disabled => "errorDisabled",
        AppErrorKind.BadInput => "errorBadInput",
        AppErrorKind.Conflict => "errorConflict",
        AppErrorKind.Server => "errorServer",
        _ => "errorUnknown",
    };

    public bool IsRetryable => Kind is AppErrorKind.Offline or AppErrorKind.RateLimited or AppErrorKind.Server;

    /// <summary>Maps an HTTP status, its problem+json body and headers.</summary>
    public static AppException FromStatus(int status, byte[]? body, HttpResponseHeaders? headers = null)
    {
        var problem = body is null ? null : JsonExtensions.Parse(body);
        var code = problem.Str("code")?.ToLowerInvariant();
        var detail = problem.Str("detail") ?? problem.Str("title") ?? problem.Str("error_message");
        string? requestId = problem.Str("requestId");
        if (requestId is null && headers is not null && headers.TryGetValues("X-Request-Id", out var ids)) requestId = ids.FirstOrDefault();
        if (code == "disabled") return new AppException(AppErrorKind.Disabled, detail, status: status);
        switch (status)
        {
            case 401: return new AppException(AppErrorKind.Unauthorized, detail, status: status);
            case 403: return new AppException(AppErrorKind.Forbidden, detail, status: status);
            case 404: return new AppException(AppErrorKind.NotFound, detail, status: status);
            case 409: return new AppException(AppErrorKind.Conflict, detail, status: status);
            case 429:
                int? retry = null;
                if (headers?.RetryAfter?.Delta is { } delta) retry = (int)Math.Ceiling(delta.TotalSeconds);
                else if (headers?.RetryAfter?.Date is { } date) retry = Math.Max(0, (int)Math.Ceiling((date - DateTimeOffset.UtcNow).TotalSeconds));
                return new AppException(AppErrorKind.RateLimited, detail, retryAfterSeconds: retry, status: status);
            case 400:
            case 422:
                return new AppException(AppErrorKind.BadInput, detail ?? "", status: status);
            default:
                return new AppException(AppErrorKind.Server, detail, requestId: requestId, status: status);
        }
    }

    /// <summary>Maps whatever a request threw.</summary>
    public static AppException From(Exception error) => error switch
    {
        AppException app => app,
        HttpRequestException http when http.StatusCode is { } code => FromStatus((int)code, null),
        HttpRequestException => new AppException(AppErrorKind.Offline, inner: error),
        TaskCanceledException when error.InnerException is TimeoutException => new AppException(AppErrorKind.Offline, inner: error),
        System.Net.Sockets.SocketException => new AppException(AppErrorKind.Offline, inner: error),
        IOException => new AppException(AppErrorKind.Offline, inner: error),
        System.Text.Json.JsonException => new AppException(AppErrorKind.InvalidResponse, inner: error),
        _ => new AppException(AppErrorKind.InvalidResponse, error.Message, inner: error),
    };

    /// <summary>GraphQL error codes (extensions.code) to the same kinds.</summary>
    public static AppException FromGraphQL(string? code, string message, string? field, string? requestId) => code?.ToUpperInvariant() switch
    {
        "FORBIDDEN" => new AppException(AppErrorKind.Forbidden, message),
        "NOT_FOUND" => new AppException(AppErrorKind.NotFound, message),
        "UNAUTHENTICATED" or "UNAUTHORIZED" => new AppException(AppErrorKind.Unauthorized, message),
        "BAD_USER_INPUT" => new AppException(AppErrorKind.BadInput, message, field: field),
        "CONFLICT" => new AppException(AppErrorKind.Conflict, message),
        "RATE_LIMITED" => new AppException(AppErrorKind.RateLimited, message),
        "DISABLED" or "INTROSPECTION_DISABLED" or "MUTATIONS_DISABLED" => new AppException(AppErrorKind.Disabled, message),
        _ => new AppException(AppErrorKind.Server, message, requestId: requestId, status: 200),
    };

    public static bool IsSuccess(HttpStatusCode status) => (int)status is >= 200 and < 300;
}
