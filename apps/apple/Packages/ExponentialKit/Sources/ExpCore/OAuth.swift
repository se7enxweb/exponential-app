// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The tokens of one signed-in site.
public struct TokenSet: Codable, Hashable, Sendable {
    public var accessToken: String
    public var refreshToken: String?
    public var expiresAt: Date?

    public init(accessToken: String, refreshToken: String?, expiresAt: Date?) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    /// True a minute before the access token runs out, so a request never leaves with a token that expires on the way.
    public func isExpired(now: Date = Date(), leeway: TimeInterval = 60) -> Bool {
        guard let expiresAt else { return false }
        return now.addingTimeInterval(leeway) >= expiresAt
    }
}

public enum OAuthError: Error, Equatable, Sendable {
    case noClientConfigured
    case stateMismatch
    /// The authorization server answered with error=... (access_denied when the person said no).
    case authorization(code: String, description: String?)
    case missingCode
    case token(status: Int, code: String?, description: String?)
    case malformedTokenResponse
    case transport(String)
}

/// A request goes out through this, so the OAuth and content code can be tested without a network.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response): (Data, URLResponse?) = try await withCheckedThrowingContinuation { continuation in
            session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (data ?? Data(), response))
                }
            }.resume()
        }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

/// The OAuth 2 authorization code flow with PKCE against the kernel's oauth/authorize view and /api/oauth/token.
///
/// The app is a public client: it holds no secret, and the code is bound to the session by the PKCE verifier.
public struct OAuthClient: Sendable {
    public let site: SiteDescriptor
    public let redirectURI: String
    public let scopes: String
    let transport: HTTPTransport
    let now: @Sendable () -> Date

    public init(site: SiteDescriptor, redirectURI: String, scopes: String,
                transport: HTTPTransport = URLSessionTransport(), now: @escaping @Sendable () -> Date = { Date() }) {
        self.site = site
        self.redirectURI = redirectURI
        self.scopes = scopes
        self.transport = transport
        self.now = now
    }

    /// One sign-in attempt: what the browser opens, and what the callback must carry.
    public struct Attempt: Sendable, Equatable {
        public let url: URL
        public let pkce: PKCE
        public let state: String
    }

    public func beginAuthorization(pkce: PKCE = PKCE(), state: String = PKCE.randomState()) throws -> Attempt {
        guard let clientID = site.clientID, !clientID.isEmpty else { throw OAuthError.noClientConfigured }
        var components = URLComponents(url: site.authorizeURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: scopes),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: pkce.method),
        ]
        return Attempt(url: components.url!, pkce: pkce, state: state)
    }

    /// The authorization code of the callback the browser was sent to.
    public static func code(fromCallback url: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = value("error") {
            // An error before the state was known (a wrong redirect) comes without state; it is still an error.
            throw OAuthError.authorization(code: error, description: value("error_description"))
        }
        guard value("state") == expectedState else { throw OAuthError.stateMismatch }
        guard let code = value("code"), !code.isEmpty else { throw OAuthError.missingCode }
        return code
    }

    public func exchange(code: String, verifier: String) async throws -> TokenSet {
        try await tokenRequest([
            "grant_type": "authorization_code",
            "client_id": site.clientID ?? "",
            "code": code,
            "redirect_uri": redirectURI,
            "code_verifier": verifier,
        ])
    }

    public func refresh(_ tokens: TokenSet) async throws -> TokenSet {
        guard let refreshToken = tokens.refreshToken else {
            throw OAuthError.token(status: 400, code: "invalid_grant", description: "No refresh token")
        }
        var fresh = try await tokenRequest([
            "grant_type": "refresh_token",
            "client_id": site.clientID ?? "",
            "refresh_token": refreshToken,
        ])
        // The kernel issues a new refresh token with every refresh; keep the old one if a server ever does not.
        if fresh.refreshToken == nil { fresh.refreshToken = refreshToken }
        return fresh
    }

    static func formBody(_ parameters: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = parameters.sorted { $0.key < $1.key }.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(body.utf8)
    }

    private func tokenRequest(_ parameters: [String: String]) async throws -> TokenSet {
        guard site.clientID?.isEmpty == false else { throw OAuthError.noClientConfigured }
        var request = URLRequest(url: site.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Self.formBody(parameters)

        let data: Data, response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch {
            throw OAuthError.transport(error.localizedDescription)
        }
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(response.statusCode) else {
            throw OAuthError.token(status: response.statusCode,
                                   code: object?["error"] as? String,
                                   description: object?["error_description"] as? String)
        }
        guard let access = object?["access_token"] as? String, !access.isEmpty else {
            throw OAuthError.malformedTokenResponse
        }
        let expiresIn: TimeInterval? = (object?["expires_in"] as? NSNumber)?.doubleValue
            ?? (object?["expires_in"] as? String).flatMap(TimeInterval.init)
        return TokenSet(accessToken: access,
                        refreshToken: object?["refresh_token"] as? String,
                        expiresAt: expiresIn.flatMap { $0 > 0 ? now().addingTimeInterval($0) : nil })
    }
}
