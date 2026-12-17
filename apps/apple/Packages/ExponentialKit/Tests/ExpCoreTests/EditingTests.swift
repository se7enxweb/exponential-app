// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
import ExponentialClient
@testable import ExpCore

/// Spec section 9 and 19: one round trip per Core datatype, in the kernel's string formats.
final class EditorValueTests: XCTestCase {
    func value(_ v: EditorValue, _ id: String = "f") -> String? { v.fieldInput(identifier: id)?.value }

    func testCoreDatatypesEncodeInTheKernelFormat() {
        XCTAssertEqual(value(.text("Hello")), "Hello")
        let rich = EditorValue.richText("<p>Hi</p>").fieldInput(identifier: "body")
        XCTAssertEqual(rich?.format, "HTML")
        XCTAssertEqual(rich?.value, "<p>Hi</p>")
        XCTAssertEqual(value(.integer(42)), "42")
        XCTAssertEqual(value(.integer(nil)), "")
        XCTAssertEqual(value(.decimal(3.5)), "3.5")
        XCTAssertEqual(value(.decimal(2)), "2")
        XCTAssertEqual(value(.boolean(true)), "1")
        XCTAssertEqual(value(.boolean(false)), "0")
        XCTAssertEqual(value(.date(Date(timeIntervalSince1970: 1793232000))), "1793232000")
        XCTAssertEqual(value(.dateTime(nil)), "")
        XCTAssertEqual(value(.time(13 * 3600 + 45 * 60)), "13:45:00")
        XCTAssertEqual(value(.url("https://exponential.earth", label: "")), "https://exponential.earth")
        XCTAssertEqual(value(.url("https://exponential.earth", label: "Home")), "https://exponential.earth|Home")
        XCTAssertEqual(value(.selection(["Red", "Blue"])), "Red|Blue")
        XCTAssertEqual(value(.relation(57)), "57")
        XCTAssertEqual(value(.relations([57, 58, 59])), "57-58-59")
        XCTAssertEqual(value(.keywords(["running", "fitness"])), "running, fitness")
        XCTAssertNil(EditorValue.file(nil, alt: "x").fieldInput(identifier: "image"), "no new file: the stored one stays")
        XCTAssertNil(EditorValue.unsupported("x").fieldInput(identifier: "matrix"), "the generic editor never writes")
        let upload = EditorValue.PendingUpload(fileName: "a.jpg", mimeType: "image/jpeg", localPath: "/tmp/a.jpg")
        let image = EditorValue.file(upload, alt: "A dog").fieldInput(identifier: "image")
        XCTAssertEqual(image?.value, "A dog")
        XCTAssertEqual(image?.upload, upload)
        XCTAssertEqual(image?.json["upload"], .null)
    }

    func testReadingStoredValues() throws {
        let decoder = ExponentialClientAPIConfiguration().codableHelper.jsonDecoder
        let article = try decoder.decode(ContentItem.self, from: Fixture.data("location_article"))
        XCTAssertEqual(EditorValue.from(article.fieldMap["title"], datatype: "ezstring"), .text("Bodyweight Circuit with Running Pyramid Workout"))
        guard case .richText(let html) = EditorValue.from(article.fieldMap["body"], datatype: "ezxmltext") else { return XCTFail() }
        XCTAssertTrue(html.contains("<h2>"))
        XCTAssertEqual(EditorValue.from(article.fieldMap["authors"], datatype: "ezobjectrelationlist"), .relations([]))
        XCTAssertEqual(EditorValue.from(article.fieldMap["teaser_intro"], datatype: "ezxmltext"), .richText(""))
        XCTAssertEqual(EditorValue.from(.string("13:45"), datatype: "eztime"), .time(49500))
        XCTAssertEqual(EditorValue.from(.dictionary(["url": .string("https://a.test"), "text": .string("A")]), datatype: "ezurl"), .url("https://a.test", label: "A"))
        XCTAssertEqual(EditorValue.from(.array([.dictionary(["id": .int(1), "name": .string("Red")])]), datatype: "ezselection"), .selection(["Red"]))
        XCTAssertEqual(EditorValue.from(.array([.string("a"), .string("b")]), datatype: "ezkeyword"), .keywords(["a", "b"]))
        XCTAssertEqual(EditorValue.from(.int(1), datatype: "ezboolean"), .boolean(true))
        if case .unsupported = EditorValue.from(.string("x"), datatype: "ezmatrix") {} else { XCTFail("generic") }
        XCTAssertTrue(EditorValue.empty(datatype: "ezstring").isEmpty)
        XCTAssertFalse(EditorValue.boolean(false).isEmpty)
    }

    func testDraftsKeepTheirValuesAcrossRestarts() throws {
        var draft = LocalDraft(siteID: "demo", parentLocationID: 2, classIdentifier: "folder", className: "Folder", language: "eng-GB")
        draft.values = ["name": .text("News"), "short_description": .richText("<p>x</p>"), "publish": .date(Date(timeIntervalSince1970: 100))]
        XCTAssertTrue(draft.remoteID.hasPrefix("app-"))
        let data = try JSONEncoder().encode([draft])
        XCTAssertEqual(try JSONDecoder().decode([LocalDraft].self, from: data), [draft])
    }
}

final class ContentWriterTests: XCTestCase {
    func writer(_ transport: StubTransport) -> ContentWriter {
        let session = SessionManager(secrets: InMemorySecretStore(), config: .exponential, transport: transport)
        let graphQL = GraphQLClient(site: demoSite, session: session, transport: transport)
        return ContentWriter(graphQL: graphQL, readFile: { _ in Data([0xFF, 0xD8]) })
    }

    func testCreateSendsTheFieldsInClassOrderWithRemoteID() async throws {
        let transport = StubTransport(json: #"{"data":{"createContent":{"status":"DRAFT","contentId":501,"nodeId":601,"version":1}}}"#)
        var draft = LocalDraft(siteID: "demo", parentLocationID: 97, classIdentifier: "ng_article", className: "Article", language: "eng-US")
        draft.values = ["title": .text("Hi"), "body": .richText("<p>B</p>"), "matrix": .unsupported("x")]
        let result = try await writer(transport).create(draft, fieldOrder: ["title", "body", "matrix"], publish: false)
        XCTAssertEqual(result, WriteResult(status: .draft, contentID: 501, nodeID: 601, version: 1))
        let body = try JSONDecoder().decode(JSONValue.self, from: XCTUnwrap(transport.lastRequest?.httpBody))
        XCTAssertEqual(body["operationName"], .string("CreateContent"))
        let vars = try XCTUnwrap(body["variables"])
        XCTAssertEqual(vars["parentId"], .int(97))
        XCTAssertEqual(vars["publish"], .bool(false))
        XCTAssertEqual(vars["remoteId"], .string(draft.remoteID))
        XCTAssertEqual(vars["fields"]?.arrayValue?.compactMap { $0["identifier"]?.stringValue }, ["title", "body"])
        XCTAssertEqual(vars["fields"]?[1]?["format"], .string("HTML"))
    }

    func testImageFieldGoesAsAMultipartUpload() async throws {
        let transport = StubTransport(json: #"{"data":{"updateContent":{"status":"PUBLISHED","contentId":5,"nodeId":7,"version":3}}}"#)
        var draft = LocalDraft(siteID: "demo", contentID: 5, parentLocationID: nil, classIdentifier: "image", className: "Image", language: nil)
        draft.values = ["name": .text("Dog"), "image": .file(.init(fileName: "dog.jpg", mimeType: "image/jpeg", localPath: "/x"), alt: "A dog")]
        let result = try await writer(transport).update(draft, fieldOrder: ["name", "image"], publish: true)
        XCTAssertEqual(result.status, .published)
        let request = try XCTUnwrap(transport.lastRequest)
        let text = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        XCTAssertTrue(text.contains(#"{"0":["variables.fields.1.upload"]}"#), text)
        XCTAssertTrue(text.contains(#"filename="dog.jpg""#))
    }

    func testConflictComesBackAsConflict() async {
        let transport = StubTransport(json: #"{"errors":[{"message":"A newer version was published.","extensions":{"code":"CONFLICT"}}]}"#)
        do {
            _ = try await writer(transport).publishDraft(contentID: 5, version: 4, expectedVersion: 3)
            XCTFail("expected a conflict")
        } catch {
            XCTAssertEqual(error as? AppError, .conflict(message: "A newer version was published."))
        }
    }

    func testLocationActions() async throws {
        let transport = StubTransport([
            .success(.init(status: 200, body: Data(#"{"data":{"hideContent":{"status":"DONE"}}}"#.utf8))),
            .success(.init(status: 200, body: Data(#"{"data":{"deleteContent":{"status":"TRASHED"}}}"#.utf8))),
        ])
        let w = writer(transport)
        let hidden = try await w.hide(nodeID: 105)
        XCTAssertEqual(hidden.status, .done)
        let trashed = try await w.trash(nodeID: 105)
        XCTAssertEqual(trashed.status, .trashed)
        let body = try JSONDecoder().decode(JSONValue.self, from: XCTUnwrap(transport.lastRequest?.httpBody))
        XCTAssertEqual(body["variables"]?["trash"], .bool(true))
    }
}

final class AdminServiceTests: XCTestCase {
    func service(_ transport: StubTransport) -> AdminService {
        let session = SessionManager(secrets: InMemorySecretStore(), config: .exponential, transport: transport)
        return AdminService(operations: OperationsClient(site: demoSite, session: session, transport: transport))
    }

    func testPathsAndMethods() async throws {
        let transport = StubTransport([
            .success(.init(status: 200, body: Data(#"{"items":[{"id":3,"read":false}],"total":1,"unread":1}"#.utf8))),
            .success(.init(status: 200, body: Data(#"{"changed":1}"#.utf8))),
            .success(.init(status: 200, body: Data(#"{"id":1,"state":"approved"}"#.utf8))),
            .success(.init(status: 200, body: Data(#"{"purged":["ez-all"]}"#.utf8))),
        ])
        let admin = service(transport)
        let list = try await admin.notifications(unreadOnly: true)
        XCTAssertEqual(AdminService.items(list).count, 1)
        XCTAssertEqual(transport.requests[0].url?.path, "/api/content/v1/notifications/notifications")
        XCTAssertTrue(transport.requests[0].url?.query?.contains("state=unread") == true)
        _ = try await admin.dismiss(3)
        XCTAssertEqual(transport.requests[1].httpMethod, "DELETE")
        _ = try await admin.approve(item: 1, comment: "Fine")
        XCTAssertEqual(transport.requests[2].url?.path, "/api/content/v1/editorial/approvals/1/approve")
        let sent = try JSONDecoder().decode(JSONValue.self, from: XCTUnwrap(transport.requests[2].httpBody))
        XCTAssertEqual(sent["comment"], .string("Fine"))
        _ = try await admin.purge(tags: [], all: true)
        let purge = try JSONDecoder().decode(JSONValue.self, from: XCTUnwrap(transport.requests[3].httpBody))
        XCTAssertEqual(purge["all"], .bool(true))
    }

    func testSetOffIsReportedAsDisabledOrNotFound() async {
        let transport = StubTransport(json: #"{"error_message":"Not Found"}"#, status: 404)
        do {
            _ = try await service(transport).cacheStatus()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? AppError, .notFound)
        }
    }

    func testHelpers() {
        let health: JSONValue = .dictionary(["status": .string("ok"), "php": .string("8.5"),
                                             "checks": .array([.dictionary(["name": .string("database"), "ok": .bool(true)])])])
        XCTAssertEqual(AdminService.healthIsOK(health), true)
        XCTAssertEqual(AdminService.healthIsOK(.dictionary(["checks": .array([.dictionary(["ok": .bool(false)])])])), false)
        XCTAssertEqual(AdminService.publishedTotal(.dictionary(["days": .array([.dictionary(["count": .int(2)]), .dictionary(["count": .int(3)])])])), 5)
        let summary = AdminService.diagnosticSummary(site: demoSite, version: nil, health: health, sets: ["health", "cache"])
        XCTAssertEqual(summary, "Site: demo.exponential.earth\nFeature sets: cache, health\nPHP: 8.5\nCheck database: ok")
    }
}

final class TranslationTests: XCTestCase {
    func testTranslationDraftUsesTranslateContentAndOldDraftsDecode() async throws {
        let transport = StubTransport(json: #"{"data":{"translateContent":{"status":"DRAFT","contentId":5,"nodeId":7,"version":2}}}"#)
        let session = SessionManager(secrets: InMemorySecretStore(), config: .exponential, transport: transport)
        let writer = ContentWriter(graphQL: GraphQLClient(site: demoSite, session: session, transport: transport))
        var draft = LocalDraft(siteID: "demo", contentID: 5, parentLocationID: 2, classIdentifier: "folder", className: "Folder", language: "ger-DE")
        draft.isTranslation = true
        draft.values = ["name": .text("Neuigkeiten")]
        let result = try await writer.translate(draft, fieldOrder: ["name"], publish: false)
        XCTAssertEqual(result.version, 2)
        let body = try JSONDecoder().decode(JSONValue.self, from: XCTUnwrap(transport.lastRequest?.httpBody))
        XCTAssertEqual(body["variables"]?["language"], .string("ger-DE"))
        // a draft written before the translation flag existed
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(LocalDraft(siteID: "s", parentLocationID: 2, classIdentifier: "c", className: "C", language: nil))) as! [String: Any]
        json["translation"] = nil
        let old = try JSONDecoder().decode(LocalDraft.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(old.isTranslation)
    }
}
