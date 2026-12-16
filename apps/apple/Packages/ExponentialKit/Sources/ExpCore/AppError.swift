// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ExponentialClient

/// The errors every screen shows, with the same meaning on every platform (spec section 15).
public enum AppError: Error, Equatable, Sendable {
    /// No connection or the site did not answer.
    case offline
    /// 401: the token is invalid or expired and could not be refreshed: sign in again.
    case unauthorized
    /// 403 / FORBIDDEN
    case forbidden
    /// 404 / NOT_FOUND: not found, or not visible to this user.
    case notFound
    /// 429 / RATE_LIMITED, with Retry-After in seconds when the server sent one.
    case rateLimited(retryAfter: Int?)
    /// The API, or a feature set, is switched off on this site (DISABLED).
    case disabled
    /// BAD_USER_INPUT: a message for one field, or for the whole form when `field` is nil.
    case badInput(field: String?, message: String)
    /// CONFLICT: someone published a newer version.
    case conflict(message: String?)
    /// 5xx / INTERNAL, with the request id to copy.
    case server(status: Int, requestID: String?)
    /// The answer was not what the contract says.
    case invalidResponse
    /// The client library does not offer this yet (spec section 18); never faked.
    case notSupported(String)

    /// The message key in the string catalog (ExpUI resolves it).
    public var messageKey: String {
        switch self {
        case .offline: return "error_offline_message"
        case .unauthorized: return "error_unauthorized_message"
        case .forbidden: return "error_forbidden_message"
        case .notFound: return "error_notfound_message"
        case .rateLimited: return "error_ratelimited_message"
        case .disabled: return "error_disabled_message"
        case .badInput: return "error_badinput_message"
        case .conflict: return "error_conflict_message"
        case .server: return "error_server_message"
        case .invalidResponse: return "error_invalid_message"
        case .notSupported: return "error_notsupported_message"
        }
    }

    public var isRetryable: Bool {
        switch self {
        case .offline, .rateLimited, .server: return true
        default: return false
        }
    }

    /// Maps an HTTP status, its problem+json body and headers.
    public static func from(status: Int, body: Data?, headers: [String: String] = [:]) -> AppError {
        let problem = body.flatMap { try? JSONDecoder().decode(ProblemBody.self, from: $0) }
        let code = problem?.code?.lowercased()
        let requestID = problem?.requestId ?? headers.value(forHeader: "X-Request-Id")
        if code == "disabled" { return .disabled }
        switch status {
        case 401: return .unauthorized
        case 403: return .forbidden
        case 404: return .notFound
        case 409: return .conflict(message: problem?.detail)
        case 429: return .rateLimited(retryAfter: headers.value(forHeader: "Retry-After").flatMap { Int($0) })
        case 400, 422: return .badInput(field: nil, message: problem?.detail ?? problem?.title ?? "")
        case 500...599: return .server(status: status, requestID: requestID)
        default: return status < 0 ? .offline : .server(status: status, requestID: requestID)
        }
    }

    /// Maps whatever a request threw: the generated client's ErrorResponse, URLError, an AppError.
    public static func from(_ error: Error) -> AppError {
        if let app = error as? AppError { return app }
        if let urlError = error as? URLError { return from(urlError) }
        if error is DecodingError { return .invalidResponse }
        if case let ErrorResponse.error(status, data, response, underlying) = error {
            if status <= 0 {
                if let urlError = underlying as? URLError { return from(urlError) }
                return underlying is DecodingError ? .invalidResponse : .offline
            }
            var headers: [String: String] = [:]
            if let http = response as? HTTPURLResponse {
                for (key, value) in http.allHeaderFields {
                    if let k = key as? String, let v = value as? String { headers[k] = v }
                }
            }
            if underlying is DecodingError { return .invalidResponse }
            return from(status: status, body: data, headers: headers)
        }
        return .invalidResponse
    }

    static func from(_ urlError: URLError) -> AppError {
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed, .secureConnectionFailed:
            return .offline
        case .userAuthenticationRequired:
            return .unauthorized
        default:
            return .offline
        }
    }

    private struct ProblemBody: Decodable {
        var title: String?
        var detail: String?
        var code: String?
        var requestId: String?
    }
}

extension Dictionary where Key == String, Value == String {
    /// Header lookup without regard to case.
    public func value(forHeader name: String) -> String? {
        let lower = name.lowercased()
        return first { $0.key.lowercased() == lower }?.value
    }
}
