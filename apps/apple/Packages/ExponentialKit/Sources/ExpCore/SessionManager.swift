// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// The signed-in state of every site (spec section 6): reads and writes the credential in the secure store, refreshes
/// an OAuth token 60 seconds before it expires or once after a 401, and signs the site out when a refresh fails, so
/// Reader keeps working anonymously.
public actor SessionManager {
    private let secrets: SecretStore
    private let config: AppConfig
    private let transport: HTTPTransport
    private let now: @Sendable () -> Date
    private var refreshing: [String: Task<Credential?, Never>] = [:]
    private var metadata: [String: OAuthMetadata] = [:]
    private let allowHTTP: Bool
    private var signedOutHandler: (@Sendable (String) -> Void)?

    public init(secrets: SecretStore, config: AppConfig, transport: HTTPTransport = URLSessionTransport(),
                allowHTTP: Bool = false, now: @escaping @Sendable () -> Date = { Date() }) {
        self.secrets = secrets
        self.config = config
        self.transport = transport
        self.allowHTTP = allowHTTP
        self.now = now
    }

    /// The transport every request of this session goes through.
    public nonisolated var httpTransport: HTTPTransport { transport }

    /// Discovery before a sign-in: the metadata, or OAuthError.noAppSignIn when the site has no sign-in for apps.
    public func discoverSignIn(site: SiteDescriptor) async throws -> OAuthMetadata {
        if let known = metadata[site.id] { return known }
        guard let found = try await OAuthDiscovery.discover(site: site, transport: transport, allowHTTP: allowHTTP) else {
            throw OAuthError.noAppSignIn
        }
        metadata[site.id] = found
        return found
    }

    /// Starts a sign-in: discovery first, so a site without app sign-in never opens the browser.
    public func beginSignIn(site: SiteDescriptor) async throws -> OAuthClient.Attempt {
        let found = try await discoverSignIn(site: site)
        return try OAuthClient(site: site, redirectURI: config.redirectURI, scopes: config.oauthScopes, metadata: found,
                               transport: transport, now: now).beginAuthorization()
    }

    /// Called with the site id when a site was signed out because its refresh token no longer works.
    public func onSignedOut(_ handler: @escaping @Sendable (String) -> Void) {
        signedOutHandler = handler
    }

    public func credential(for site: SiteDescriptor) -> Credential? {
        secrets.credential(forSite: site.id)
    }

    public func isSignedIn(_ site: SiteDescriptor) -> Bool {
        credential(for: site) != nil
    }

    public func oauthClient(for site: SiteDescriptor) -> OAuthClient {
        OAuthClient(site: site, redirectURI: config.redirectURI, scopes: config.oauthScopes, metadata: metadata[site.id],
                    transport: transport, now: now)
    }

    /// Finishes a sign-in: checks the callback, exchanges the code, stores the tokens.
    public func completeSignIn(site: SiteDescriptor, attempt: OAuthClient.Attempt, callback: URL) async throws {
        let client = oauthClient(for: site)
        let code = try OAuthClient.code(fromCallback: callback, expectedState: attempt.state)
        let tokens = try await client.exchange(code: code, verifier: attempt.pkce.verifier)
        try secrets.store(.oauth(tokens), forSite: site.id)
    }

    public func signIn(site: SiteDescriptor, apiKey: String) throws {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw AppError.badInput(field: "apiKey", message: "") }
        try secrets.store(.apiKey(key), forSite: site.id)
    }

    public func signOut(site: SiteDescriptor) {
        refreshing[site.id]?.cancel()
        refreshing[site.id] = nil
        secrets.removeCredential(forSite: site.id)
    }

    /// The bearer token for a request, refreshed first when it is about to expire. Nil: anonymous.
    public func bearer(for site: SiteDescriptor, forceRefresh: Bool = false) async -> String? {
        guard let credential = credential(for: site) else { return nil }
        guard case .oauth(let tokens) = credential else { return credential.bearer }
        if !forceRefresh && !tokens.isExpired(now: now()) { return tokens.accessToken }
        return await refresh(site: site, tokens: tokens)?.bearer
    }

    /// One refresh per site at a time: parallel requests wait for the same answer.
    private func refresh(site: SiteDescriptor, tokens: TokenSet) async -> Credential? {
        if let running = refreshing[site.id] { return await running.value }
        // One refresh per site at a time: with rotation a refresh token is good once, and a second use revokes the
        // sign-in (kernel: exp_refresh_token_reuse_detection).
        let known = metadata[site.id]
        let config = self.config, transport = self.transport, allowHTTP = self.allowHTTP, now = self.now
        let secrets = self.secrets
        let task = Task<Credential?, Never> {
            let found: OAuthMetadata?
            if let known {
                found = known
            } else {
                found = try? await OAuthDiscovery.discover(site: site, transport: transport, allowHTTP: allowHTTP)
            }
            let client = OAuthClient(site: site, redirectURI: config.redirectURI, scopes: config.oauthScopes, metadata: found,
                                     transport: transport, now: now)
            do {
                let fresh = try await client.refresh(tokens)
                try secrets.store(.oauth(fresh), forSite: site.id)
                return .oauth(fresh)
            } catch OAuthError.transport {
                // Offline: keep the tokens and try again later; the request will fail as offline anyway.
                return .oauth(tokens)
            } catch {
                secrets.removeCredential(forSite: site.id)
                return nil
            }
        }
        refreshing[site.id] = task
        let result = await task.value
        refreshing[site.id] = nil
        if result == nil { signedOutHandler?(site.id) }
        return result
    }
}
