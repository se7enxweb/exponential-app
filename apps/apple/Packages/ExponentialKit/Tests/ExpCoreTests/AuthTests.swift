// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import ExpCore

final class PKCETests: XCTestCase {
    func testRFC7636AppendixBVector() {
        let pkce = PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        XCTAssertEqual(pkce.challenge, "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        XCTAssertEqual(pkce.method, "S256")
    }

    func testPortableSHA256MatchesKnownDigests() {
        let hex = { (d: Data) in d.map { String(format: "%02x", $0) }.joined() }
        XCTAssertEqual(hex(SHA256Digest.portable(Data("abc".utf8))), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(hex(SHA256Digest.portable(Data())), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        let long = Data(repeating: 0x61, count: 1000)
        XCTAssertEqual(SHA256Digest.portable(long), SHA256Digest.hash(long))
    }

    func testRandomVerifierFollowsSpec() {
        let a = PKCE(), b = PKCE()
        XCTAssertEqual(a.verifier.count, 64)
        XCTAssertTrue(PKCE.isValidVerifier(a.verifier))
        XCTAssertNotEqual(a.verifier, b.verifier)
        XCTAssertEqual(a.challenge.count, 43)
        XCTAssertEqual(PKCE.randomState().count, 43)
        XCTAssertFalse(PKCE.isValidVerifier("short"))
        XCTAssertFalse(PKCE.isValidVerifier(String(repeating: "a", count: 50) + "!"))
    }
}

final class OAuthTests: XCTestCase {
    let site = SiteDescriptor(id: "demo", name: "Demo", baseURL: URL(string: "https://www.example.com/site")!, clientID: "exponential-app")

    func client(_ transport: HTTPTransport, now: Date = Date(timeIntervalSince1970: 1_000_000)) -> OAuthClient {
        OAuthClient(site: site, redirectURI: AppConfig.exponential.redirectURI, scopes: "read edit", transport: transport, now: { now })
    }

    func testAuthorizationURLCarriesPKCEAndState() throws {
        let attempt = try client(StubTransport([])).beginAuthorization(pkce: PKCE(verifier: String(repeating: "v", count: 64)), state: "s1")
        let components = try XCTUnwrap(URLComponents(url: attempt.url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.host, "www.example.com")
        XCTAssertEqual(components.path, "/site/oauth/authorize", "authorize is a module view: below the siteaccess path")
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["response_type"], "code")
        XCTAssertEqual(items["client_id"], "exponential-app")
        XCTAssertEqual(items["redirect_uri"], "earth.exponential.app:/oauth/callback")
        XCTAssertEqual(items["state"], "s1")
        XCTAssertEqual(items["code_challenge_method"], "S256")
        XCTAssertEqual(items["code_challenge"], attempt.pkce.challenge)
    }

    func testScopeParameterIsAlwaysSentEvenWhenEmpty() throws {
        for scopes in ["", "   ", "read"] {
            let client = OAuthClient(site: site, redirectURI: "earth.exponential.app:/oauth/callback", scopes: scopes, transport: StubTransport([]))
            let url = try client.beginAuthorization().url
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let scope = try XCTUnwrap(items.first { $0.name == "scope" }, "scope missing for \"\(scopes)\"")
            XCTAssertEqual(scope.value ?? "", scopes.trimmingCharacters(in: .whitespaces))
            XCTAssertTrue(url.absoluteString.contains("scope="), url.absoluteString)
        }
    }

    func testNoClientIDMeansNoSignIn() {
        var anonymous = site
        anonymous.clientID = nil
        let c = OAuthClient(site: anonymous, redirectURI: "x:/cb", scopes: "read")
        XCTAssertThrowsError(try c.beginAuthorization()) { XCTAssertEqual($0 as? OAuthError, .noClientConfigured) }
    }

    func testCallbackParsing() throws {
        XCTAssertEqual(try OAuthClient.code(fromCallback: URL(string: "earth.exponential.app:/oauth/callback?code=abc&state=s1")!, expectedState: "s1"), "abc")
        XCTAssertThrowsError(try OAuthClient.code(fromCallback: URL(string: "earth.exponential.app:/oauth/callback?code=abc&state=other")!, expectedState: "s1")) {
            XCTAssertEqual($0 as? OAuthError, .stateMismatch)
        }
        XCTAssertThrowsError(try OAuthClient.code(fromCallback: URL(string: "earth.exponential.app:/oauth/callback?error=access_denied&state=s1")!, expectedState: "s1")) {
            XCTAssertEqual($0 as? OAuthError, .authorization(code: "access_denied", description: nil))
        }
        XCTAssertThrowsError(try OAuthClient.code(fromCallback: URL(string: "earth.exponential.app:/oauth/callback?state=s1")!, expectedState: "s1")) {
            XCTAssertEqual($0 as? OAuthError, .missingCode)
        }
    }

    func testTokenExchangePostsTheVerifierToTheTokenEndpoint() async throws {
        let transport = StubTransport(json: #"{"access_token":"at","refresh_token":"rt","expires_in":3600}"#)
        let tokens = try await client(transport).exchange(code: "c0de", verifier: "ver")
        XCTAssertEqual(tokens, TokenSet(accessToken: "at", refreshToken: "rt", expiresAt: Date(timeIntervalSince1970: 1_003_600)))
        let request = try XCTUnwrap(transport.lastRequest)
        XCTAssertEqual(request.url?.absoluteString, "https://www.example.com/api/auth/v1/oauth/token")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
        XCTAssertEqual(StubTransport.formFields(request), [
            "grant_type": "authorization_code", "client_id": "exponential-app", "code": "c0de",
            "redirect_uri": "earth.exponential.app:/oauth/callback", "code_verifier": "ver",
        ])
    }

    func testTokenErrorIsReported() async {
        let transport = StubTransport(json: #"{"error":"invalid_grant","error_description":"Code expired"}"#, status: 400)
        do {
            _ = try await client(transport).exchange(code: "c", verifier: "v")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? OAuthError, .token(status: 400, code: "invalid_grant", description: "Code expired"))
        }
    }

    func testRefreshKeepsTheOldRefreshTokenWhenNoNewOneComes() async throws {
        let transport = StubTransport(json: #"{"access_token":"new","expires_in":"60"}"#)
        let fresh = try await client(transport).refresh(TokenSet(accessToken: "old", refreshToken: "rt", expiresAt: nil))
        XCTAssertEqual(fresh.accessToken, "new")
        XCTAssertEqual(fresh.refreshToken, "rt")
        XCTAssertEqual(StubTransport.formFields(transport.lastRequest)["grant_type"], "refresh_token")
    }

    func testFormBodyEncodesReservedCharacters() {
        let body = String(data: OAuthClient.formBody(["redirect_uri": "a:/b?c=d&e", "x": "1 2+"]), encoding: .utf8)
        XCTAssertEqual(body, "redirect_uri=a%3A%2Fb%3Fc%3Dd%26e&x=1%202%2B")
    }

    func testTokenExpiryLeeway() {
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertFalse(TokenSet(accessToken: "a", refreshToken: nil, expiresAt: now.addingTimeInterval(120)).isExpired(now: now))
        XCTAssertTrue(TokenSet(accessToken: "a", refreshToken: nil, expiresAt: now.addingTimeInterval(30)).isExpired(now: now))
        XCTAssertFalse(TokenSet(accessToken: "a", refreshToken: nil, expiresAt: nil).isExpired(now: now))
    }
}

final class SessionManagerTests: XCTestCase {
    let site = SiteDescriptor(id: "demo", name: "Demo", baseURL: URL(string: "https://www.example.com")!)
    let now = Date(timeIntervalSince1970: 5000)

    func testValidTokenIsUsedAsIs() async throws {
        let secrets = InMemorySecretStore()
        try secrets.store(.oauth(TokenSet(accessToken: "at", refreshToken: "rt", expiresAt: now.addingTimeInterval(600))), forSite: "demo")
        let manager = SessionManager(secrets: secrets, config: .exponential, transport: StubTransport([]), now: { [now] in now })
        let bearer = await manager.bearer(for: site)
        XCTAssertEqual(bearer, "at")
    }

    func testExpiringTokenIsRefreshedAndStored() async throws {
        let secrets = InMemorySecretStore()
        try secrets.store(.oauth(TokenSet(accessToken: "old", refreshToken: "rt", expiresAt: now.addingTimeInterval(10))), forSite: "demo")
        let transport = StubTransport(json: #"{"access_token":"new","refresh_token":"rt2","expires_in":3600}"#)
        let manager = SessionManager(secrets: secrets, config: .exponential, transport: transport, now: { [now] in now })
        let bearer = await manager.bearer(for: site)
        XCTAssertEqual(bearer, "new")
        XCTAssertEqual(secrets.credential(forSite: "demo"), .oauth(TokenSet(accessToken: "new", refreshToken: "rt2", expiresAt: now.addingTimeInterval(3600))))
    }

    func testFailedRefreshSignsTheSiteOut() async throws {
        let secrets = InMemorySecretStore()
        try secrets.store(.oauth(TokenSet(accessToken: "old", refreshToken: "rt", expiresAt: now)), forSite: "demo")
        let transport = StubTransport(json: #"{"error":"invalid_grant"}"#, status: 400)
        let manager = SessionManager(secrets: secrets, config: .exponential, transport: transport, now: { [now] in now })
        let signedOut = expectation(description: "signed out")
        await manager.onSignedOut { id in
            XCTAssertEqual(id, "demo")
            signedOut.fulfill()
        }
        let bearer = await manager.bearer(for: site)
        XCTAssertNil(bearer)
        XCTAssertNil(secrets.credential(forSite: "demo"))
        await fulfillment(of: [signedOut], timeout: 2)
    }

    func testOfflineRefreshKeepsTheTokens() async throws {
        let secrets = InMemorySecretStore()
        let tokens = TokenSet(accessToken: "old", refreshToken: "rt", expiresAt: now)
        try secrets.store(.oauth(tokens), forSite: "demo")
        let manager = SessionManager(secrets: secrets, config: .exponential, transport: StubTransport([]), now: { [now] in now })
        _ = await manager.bearer(for: site)
        XCTAssertEqual(secrets.credential(forSite: "demo"), .oauth(tokens))
    }

    func testAPIKeyIsABearerWithoutRefresh() async throws {
        let secrets = InMemorySecretStore()
        let manager = SessionManager(secrets: secrets, config: .exponential, transport: StubTransport([]))
        try await manager.signIn(site: site, apiKey: "  expk_123 ")
        let bearer = await manager.bearer(for: site, forceRefresh: true)
        XCTAssertEqual(bearer, "expk_123")
        await manager.signOut(site: site)
        let after = await manager.bearer(for: site)
        XCTAssertNil(after)
    }

    func testCompleteSignInStoresTokens() async throws {
        let secrets = InMemorySecretStore()
        let transport = StubTransport(json: #"{"access_token":"at","refresh_token":"rt","expires_in":3600}"#)
        let manager = SessionManager(secrets: secrets, config: .exponential, transport: transport, now: { [now] in now })
        let attempt = try await manager.oauthClient(for: site).beginAuthorization(state: "st")
        try await manager.completeSignIn(site: site, attempt: attempt, callback: URL(string: "earth.exponential.app:/oauth/callback?code=c&state=st")!)
        let signedIn = await manager.isSignedIn(site)
        XCTAssertTrue(signedIn)
        XCTAssertEqual(StubTransport.formFields(transport.lastRequest)["code_verifier"], attempt.pkce.verifier)
    }
}
