// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
import ExponentialClient
@testable import ExpCore

/// A kernel answering by method and path, for the two generations the app must handle: an older kernel (no
/// metadata document, no editorial operations: 404 as REST answers unknown routes) and a 6.0.15 kernel with the
/// extended contract (discovery, editorial.*).
final class MockKernel: HTTPTransport, @unchecked Sendable {
    enum Generation { case old, new }
    let generation: Generation
    private let lock = NSLock()
    private var _requests: [URLRequest] = []

    init(_ generation: Generation) {
        self.generation = generation
    }

    var requests: [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return _requests
    }

    private func record(_ request: URLRequest) {
        lock.lock(); defer { lock.unlock() }
        _requests.append(request)
    }

    static let metadata = #"""
    {"issuer":"https://demo.exponential.earth","authorization_endpoint":"https://demo.exponential.earth/oauth/authorize",
     "token_endpoint":"https://demo.exponential.earth/api/auth/v1/oauth/token","response_types_supported":["code"],
     "grant_types_supported":["authorization_code","refresh_token"],"code_challenge_methods_supported":["S256"],
     "exp_refresh_token_rotation":true}
    """#

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        record(request)
        let path = request.url?.path ?? ""
        let method = request.httpMethod ?? "GET"
        func answer(_ status: Int, _ body: String) -> (Data, HTTPURLResponse) {
            (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                              headerFields: ["Content-Type": "application/json"])!)
        }
        let notFound = answer(404, #"{"error_message":"Not Found"}"#)
        if path == "/api/graphql" {
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            if body.contains("CreateContent") { return answer(200, #"{"data":{"createContent":{"status":"DRAFT","contentId":900,"nodeId":901,"version":1}}}"#) }
            if body.contains("DiscardDraft") { return answer(200, #"{"data":{"discardDraft":{"status":"DELETED"}}}"#) }
            if body.contains("HideContent") { return answer(200, #"{"data":{"hideContent":{"status":"DONE"}}}"#) }
            if body.contains("CreatePreviewToken") { return answer(200, #"{"data":{"createPreviewToken":{"token":"gql-token","expires":"x","contentId":5,"version":3,"language":"eng-US"}}}"#) }
            return answer(200, #"{"data":{}}"#)
        }
        guard generation == .new else { return notFound }
        switch (method, path) {
        case ("GET", "/.well-known/oauth-authorization-server"):
            return answer(200, Self.metadata)
        case ("GET", "/api/content/v1/editorial/capabilities"):
            return answer(200, #"{"mutationsEnabled":true,"draftEditing":false,"editLocks":true,"maxUploadSize":10485760,"languages":["eng-US","ger-DE"]}"#)
        case ("POST", "/api/content/v1/editorial/content"):
            return answer(200, #"{"status":"DRAFT","contentId":700,"nodeId":701,"version":1}"#)
        case ("POST", "/api/content/v1/editorial/locations/105/hide"):
            return answer(200, #"{"status":"DONE","nodeId":105}"#)
        case ("POST", "/api/content/v1/editorial/objects/5/versions/3/discard"):
            return answer(200, #"{"objectId":5,"version":3,"status":"draft","creatorId":14,"mine":true,"created":"2026-12-17T08:00:00Z","modified":"2026-12-17T08:00:00Z","initialLanguage":"eng-US","languages":["eng-US"]}"#)
        case ("GET", "/api/content/v1/editorial/my-drafts"):
            return answer(200, #"{"items":[{"objectId":5,"version":3,"status":"draft","creatorId":14,"mine":true,"created":"2026-12-17T08:00:00Z","modified":"2026-12-17T08:00:00Z","initialLanguage":"eng-US","languages":["eng-US"],"language":"eng-US","name":"Spring news","classIdentifier":"article"}],"total":1,"offset":0,"limit":50}"#)
        case ("POST", "/api/content/v1/editorial/objects/5/versions/3/preview-token"):
            return answer(200, #"{"token":"rest-token","expires":"2026-12-17T09:00:00Z","contentId":5,"version":3,"language":"eng-US"}"#)
        default:
            return notFound
        }
    }
}

final class KernelGenerationsTests: XCTestCase {
    let site = SiteDescriptor(id: "demo", name: "Demo", baseURL: URL(string: "https://demo.exponential.earth")!)

    func session(_ kernel: MockKernel) -> SessionManager {
        SessionManager(secrets: InMemorySecretStore(), config: .exponential, transport: kernel)
    }

    // MARK: Sign-in discovery

    func testNewKernelSignInUsesTheMetadataEndPoints() async throws {
        let kernel = MockKernel(.new)
        let manager = session(kernel)
        let attempt = try await manager.beginSignIn(site: site)
        XCTAssertEqual(attempt.url.host, "demo.exponential.earth")
        XCTAssertEqual(attempt.url.path, "/oauth/authorize")
        XCTAssertTrue(attempt.url.query?.contains("code_challenge_method=S256") == true)
        let client = await manager.oauthClient(for: site)
        XCTAssertEqual(client.tokenURL.absoluteString, "https://demo.exponential.earth/api/auth/v1/oauth/token")
    }

    func testOldKernelHasNoAppSignInAndNoBrowserOpens() async {
        let kernel = MockKernel(.old)
        do {
            _ = try await session(kernel).beginSignIn(site: site)
            XCTFail("an older kernel offers no sign-in for apps")
        } catch {
            XCTAssertEqual(error as? OAuthError, .noAppSignIn)
        }
        XCTAssertEqual(kernel.requests.map { $0.url?.path ?? "" },
                       ["/.well-known/oauth-authorization-server", "/api/auth/v1/oauth/metadata"])
    }

    func testDiscoveryTellsOfflineApart() async {
        do {
            _ = try await OAuthDiscovery.discover(site: site, transport: OfflineTransport())
            XCTFail("expected offline")
        } catch {
            XCTAssertEqual(error as? AppError, .offline)
        }
    }

    func testMetadataWithoutS256IsNotUsable() throws {
        let plain = MockKernel.metadata.replacingOccurrences(of: #"["S256"]"#, with: #"["plain"]"#)
        let metadata = try JSONDecoder().decode(OAuthMetadata.self, from: Data(plain.utf8))
        XCTAssertFalse(metadata.isUsable())
        let http = MockKernel.metadata.replacingOccurrences(of: "https://demo.exponential.earth/oauth", with: "http://demo.exponential.earth/oauth")
        XCTAssertFalse(try JSONDecoder().decode(OAuthMetadata.self, from: Data(http.utf8)).isUsable())
    }

    // MARK: Writes

    func writer(_ kernel: MockKernel) async -> ContentWriter {
        let manager = session(kernel)
        let api = APIContext(site: site, session: manager, transport: kernel)
        let caps = await ContentWriter.editorialCapabilities(api)
        return ContentWriter(graphQL: GraphQLClient(site: site, session: manager, transport: kernel), api: api, capabilities: caps)
    }

    func testNewKernelWritesThroughTheGeneratedOperations() async throws {
        let kernel = MockKernel(.new)
        let w = await writer(kernel)
        XCTAssertEqual(w.capabilities?.draftEditing, false)
        var draft = LocalDraft(siteID: "demo", parentLocationID: 97, classIdentifier: "article", className: "Article", language: "eng-US")
        draft.values = ["title": .text("Hello"), "body": .richText("<p>B</p>")]
        let created = try await w.create(draft, fieldOrder: ["title", "body"], publish: false)
        XCTAssertEqual(created, WriteResult(status: .draft, contentID: 700, nodeID: 701, version: 1))
        let createRequest = try XCTUnwrap(kernel.requests.first { $0.url?.path == "/api/content/v1/editorial/content" })
        let body = try JSONDecoder().decode(APIJSON.self, from: XCTUnwrap(createRequest.httpBody))
        XCTAssertEqual(body["parentNodeId"], .int(97))
        XCTAssertEqual(body["remoteId"], .string(draft.remoteID))
        XCTAssertEqual(body["fields"]?[1]?["format"], .string("HTML"))
        let hidden = try await w.hide(nodeID: 105)
        XCTAssertEqual(hidden.status, .done)
        let discarded = try await w.discardDraft(contentID: 5, version: 3)
        XCTAssertEqual(discarded.status, .deleted)
        let drafts = try await w.myDrafts()
        XCTAssertEqual(drafts.map(\.name), ["Spring news"])
        let token = try await w.previewToken(contentID: 5, version: 3, language: "eng-US")
        XCTAssertEqual(token, "rest-token")
        XCTAssertFalse(kernel.requests.contains { $0.url?.path == "/api/graphql" }, "no GraphQL needed for these")
    }

    func testNewKernelStillSendsUploadsThroughGraphQL() async throws {
        let kernel = MockKernel(.new)
        let manager = session(kernel)
        let api = APIContext(site: site, session: manager, transport: kernel)
        let w = ContentWriter(graphQL: GraphQLClient(site: site, session: manager, transport: kernel), api: api,
                              capabilities: await ContentWriter.editorialCapabilities(api), readFile: { _ in Data([1]) })
        var draft = LocalDraft(siteID: "demo", parentLocationID: 97, classIdentifier: "image", className: "Image", language: nil)
        draft.values = ["image": .file(.init(fileName: "a.jpg", mimeType: "image/jpeg", localPath: "/x"), alt: "A")]
        let created = try await w.create(draft, fieldOrder: ["image"], publish: true)
        XCTAssertEqual(created.contentID, 900)
        XCTAssertEqual(kernel.requests.last?.url?.path, "/api/graphql")
    }

    func testOldKernelWritesThroughGraphQL() async throws {
        let kernel = MockKernel(.old)
        let w = await writer(kernel)
        XCTAssertNil(w.capabilities)
        var draft = LocalDraft(siteID: "demo", parentLocationID: 97, classIdentifier: "article", className: "Article", language: nil)
        draft.values = ["title": .text("Hello")]
        let created = try await w.create(draft, fieldOrder: ["title"], publish: false)
        XCTAssertEqual(created.contentID, 900)
        let hidden = try await w.hide(nodeID: 105)
        XCTAssertEqual(hidden.status, .done)
        let token = try await w.previewToken(contentID: 5, version: 3, language: nil)
        XCTAssertEqual(token, "gql-token")
        do {
            _ = try await w.myDrafts()
            XCTFail("my drafts needs the editorial set")
        } catch {
            XCTAssertEqual(error as? AppError, .notSupported("editorial.myDrafts"))
        }
    }

    // MARK: Reads

    func testResolveSendsBothURLAliasAndPath() async throws {
        let kernel = MockKernel(.old)
        let reader = LiveContentReader(site: site, session: session(kernel), cache: ResponseCache(directory: nil), transport: kernel)
        _ = try? await reader.resolve(path: "/fitness/running")
        let request = try XCTUnwrap(kernel.requests.first { $0.url?.path == "/api/content/v1/resolve" })
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "urlAlias" }?.value, "/fitness/running")
        XCTAssertEqual(items.first { $0.name == "path" }?.value, "/fitness/running")
    }

    func testStructuredTagsWinOverTheRawString() {
        let tags: APIJSON = .array([
            .dictionary(["id": .int(37), "keyword": .string("Running"), "parentId": .int(36), "mainTagId": .int(37), "languages": .array([])]),
            .dictionary(["id": .int(32), "keyword": .string("Workout"), "parentId": .int(36), "mainTagId": .int(32), "languages": .array([])]),
        ])
        XCTAssertEqual(FieldInterpreter.interpret(tags), .tags(["Running", "Workout"]))
    }

    func testDraftFormValuesAndStoredRichText() {
        XCTAssertEqual(EditorValue.fromForm(datatype: "ezstring", text: "Hi", int: nil, float: nil), .text("Hi"))
        XCTAssertEqual(EditorValue.fromForm(datatype: "ezboolean", text: nil, int: 1, float: nil), .boolean(true))
        XCTAssertEqual(EditorValue.fromForm(datatype: "ezinteger", text: nil, int: 42, float: nil), .integer(42))
        XCTAssertEqual(EditorValue.fromForm(datatype: "ezdate", text: nil, int: 0, float: nil), .date(nil))
        let xml = #"<?xml version="1.0" encoding="utf-8"?><section xmlns:custom="x"><section><header>Plan</header><paragraph>Run <strong>daily</strong></paragraph></section></section>"#
        XCTAssertEqual(KernelXML.html(fromStored: xml), "<h2>Plan</h2><p>Run <strong>daily</strong></p>")
        XCTAssertEqual(RichTextParser.parse(KernelXML.html(fromStored: xml)).count, 2)
    }
}

struct OfflineTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        throw URLError(.notConnectedToInternet)
    }
}
