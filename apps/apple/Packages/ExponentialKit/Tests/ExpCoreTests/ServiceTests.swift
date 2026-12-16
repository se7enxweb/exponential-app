// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
import ExponentialClient
@testable import ExpCore

final class ResponseCacheTests: XCTestCase {
    func testStoreLookupAndPrivateRemoval() async {
        let cache = ResponseCache(directory: nil)
        let anonymous = ResponseCache.key(url: "https://x/a", userID: nil)
        let signedIn = ResponseCache.key(url: "https://x/a", userID: "signed-in")
        XCTAssertNotEqual(anonymous, signedIn)
        await cache.store(Data("1".utf8), for: anonymous, etag: "W/\"1\"", isPrivate: false)
        await cache.store(Data("2".utf8), for: signedIn, etag: nil, isPrivate: true)
        let etag = await cache.etag(for: anonymous)
        XCTAssertEqual(etag, "W/\"1\"")
        await cache.removePrivate()
        let gone = await cache.lookup(signedIn)
        let kept = await cache.lookup(anonymous)
        XCTAssertNil(gone)
        XCTAssertEqual(kept?.data, Data("1".utf8))
    }

    func testLeastRecentlyUsedEvictionSparesPinned() async {
        let clock = TestClock()
        let cache = ResponseCache(directory: nil, limitBytes: 25, now: { clock.tick() })
        await cache.store(Data(count: 10), for: "a", etag: nil, isPrivate: false)
        await cache.setPinned(true, for: "a", title: "A")
        await cache.store(Data(count: 10), for: "b", etag: nil, isPrivate: false)
        await cache.store(Data(count: 10), for: "c", etag: nil, isPrivate: false)
        let a = await cache.lookup("a"), b = await cache.lookup("b"), c = await cache.lookup("c")
        XCTAssertNotNil(a, "pinned stays")
        XCTAssertNil(b, "oldest unpinned goes")
        XCTAssertNotNil(c)
        let pinned = await cache.pinnedEntries
        XCTAssertEqual(pinned.map(\.title), ["A"])
    }

    func testPersistsAcrossInstances() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("exp-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = ResponseCache(directory: dir)
        await first.store(Data("body".utf8), for: "k", etag: "e", isPrivate: false)
        let second = ResponseCache(directory: dir)
        let stored = await second.lookup("k")
        XCTAssertEqual(stored?.data, Data("body".utf8))
        XCTAssertEqual(stored?.entry.etag, "e")
    }
}

final class GraphQLTests: XCTestCase {
    let documents = GraphQLDocuments.all()

    func testSharedDocumentsAreBundled() {
        XCTAssertTrue(documents.contains("mutation CreateContent"))
        for name in ["Session", "ContentVersion", "CreateContent", "UpdateContent", "PublishDraft", "DiscardDraft",
                     "UploadImage", "AddLocation", "MoveContent", "HideContent", "RevealContent", "DeleteLocation"] {
            XCTAssertNotNil(GraphQLDocuments.operation(name, in: documents), name)
        }
        let session = GraphQLDocuments.operation("Session", in: documents)!
        XCTAssertTrue(session.hasPrefix("query Session"))
        XCTAssertTrue(session.hasSuffix("}"))
        XCTAssertFalse(session.contains("mutation"))
        XCTAssertNil(GraphQLDocuments.operation("Session2", in: documents))
    }

    func testSessionQueryAndCapabilities() async throws {
        let transport = StubTransport([.success(.init(status: 200, body: try Fixture.data("graphql_session_anonymous")))])
        let client = GraphQLClient(site: demoSite, session: SessionManager(secrets: InMemorySecretStore(), config: .exponential, transport: transport),
                                   transport: transport, documents: documents)
        let data = try await client.run("Session")
        var caps = SiteCapabilities()
        caps.apply(session: data)
        XCTAssertEqual(caps.rootNodeID, 97)
        XCTAssertEqual(caps.user?.anonymous, true)
        XCTAssertEqual(caps.translations.map(\.code), ["eng-US", "ger-DE"])
        XCTAssertEqual(caps.availableModes(config: .init()), [.reader], "anonymous: Reader only")
        let request = try XCTUnwrap(transport.lastRequest)
        XCTAssertEqual(request.url?.absoluteString, "https://demo.exponential.earth/api/graphql")
        let body = try JSONDecoder().decode(JSONValue.self, from: request.httpBody!)
        XCTAssertEqual(body["operationName"], .string("Session"))
    }

    func testErrorsAreMapped() async throws {
        let json = #"{"errors":[{"message":"Title is required","extensions":{"code":"BAD_USER_INPUT","field":"title"}}]}"#
        let transport = StubTransport(json: json)
        let client = GraphQLClient(site: demoSite, session: SessionManager(secrets: InMemorySecretStore(), config: .exponential, transport: transport),
                                   transport: transport, documents: documents)
        do {
            _ = try await client.run("CreateContent", variables: ["parentId": .int(2), "classIdentifier": .string("folder"), "fields": .array([])])
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? AppError, .badInput(field: "title", message: "Title is required"))
        }
        XCTAssertEqual(GraphQLError(message: "", code: "CONFLICT").appError, .conflict(message: ""))
        XCTAssertEqual(GraphQLError(message: "", code: "FORBIDDEN").appError, .forbidden)
    }

    func testMultipartUploadFollowsTheGraphQLMultipartSpec() async throws {
        let transport = StubTransport(json: #"{"data":{"uploadImage":{"status":"PUBLISHED","contentId":5,"nodeId":7,"version":1}}}"#)
        let client = GraphQLClient(site: demoSite, session: SessionManager(secrets: InMemorySecretStore(), config: .exponential, transport: transport),
                                   transport: transport, documents: documents)
        let data = try await client.run("UploadImage", variables: ["parentId": .int(51), "alt": .string("A dog")],
                                        upload: GraphQLUpload(data: Data([1, 2, 3]), fileName: "dog.jpg", mimeType: "image/jpeg"))
        XCTAssertEqual(data["uploadImage"]?["nodeId"]?.asInt, 7)
        let request = try XCTUnwrap(transport.lastRequest)
        XCTAssertTrue(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
        let body = String(decoding: request.httpBody!, as: UTF8.self)
        XCTAssertTrue(body.contains(#"name="operations""#))
        XCTAssertTrue(body.contains(#"{"0":["variables.file"]}"#))
        XCTAssertTrue(body.contains(#"name="0"; filename="dog.jpg""#))
        XCTAssertTrue(body.contains(#""file":null"#))
    }
}

final class CapabilitiesTests: XCTestCase {
    func signedIn() -> SiteCapabilities {
        var caps = SiteCapabilities()
        caps.apply(session: .dictionary(["currentUser": .dictionary(["id": .int(14), "name": .string("Editor"), "anonymous": .bool(false)])]))
        return caps
    }

    func testModesFollowAccessCheck() {
        var caps = signedIn()
        caps.apply(operations: .dictionary(["sets": .array([.dictionary(["set": .string("access")]), .dictionary(["set": .string("operations")])])]))
        caps.apply(accessCheck: .dictionary(["items": .array([
            .dictionary(["module": .string("content"), "function": .string("create"), "access": .string("limited")]),
            .dictionary(["module": .string("setup"), "function": .string("managecache"), "access": .string("no")]),
        ])]))
        XCTAssertEqual(caps.availableModes(config: .init()), [.reader, .editor])
        caps.functions["user/read"] = "yes"
        XCTAssertEqual(caps.availableModes(config: .init()), [.reader, .editor, .admin])
        var noAdmin = AppConfig.Modes()
        noAdmin.admin = false
        XCTAssertEqual(caps.availableModes(config: noAdmin), [.reader, .editor])
    }

    func testWithoutAccessSetEditorFollowsSignInAndAdminFollowsSets() {
        var caps = signedIn()
        XCTAssertEqual(caps.availableModes(config: .init()), [.reader, .editor])
        caps.apply(operations: .dictionary(["sets": .array([.dictionary(["set": .string("health")])])]))
        XCTAssertEqual(caps.availableModes(config: .init()), [.reader, .editor, .admin])
    }
}

final class SiteProbeTests: XCTestCase {
    func testClassification() throws {
        XCTAssertEqual(SiteProbe.classify(status: 200, body: try Fixture.data("version"), headers: [:]),
                       .ok(name: "", kernel: "6.0.15stable", siteaccess: "site"))
        XCTAssertEqual(SiteProbe.classify(status: 404, body: Data(#"{"code":"disabled"}"#.utf8), headers: [:]), .apiDisabled)
        XCTAssertEqual(SiteProbe.classify(status: 404, body: Data(#"{"error_message":"Not Found"}"#.utf8), headers: [:]), .tooOld)
        XCTAssertEqual(SiteProbe.classify(status: 404, body: Data("<html>".utf8), headers: [:]), .notExponential)
        XCTAssertEqual(SiteProbe.classify(status: 200, body: Data("<html>".utf8), headers: [:]), .notExponential)
    }

    func testProbe() async {
        let probe = SiteProbe(transport: StubTransport([]))
        let (result, _) = await probe.probe("demo.exponential.earth")
        XCTAssertEqual(result, .unreachable)
        let (invalid, _) = await probe.probe("http://demo.exponential.earth")
        XCTAssertEqual(invalid, .invalidAddress)
    }
}
