// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import XCTest
import ExponentialClient
@testable import ExpCore

final class AppConfigTests: XCTestCase {
    func testRepositoryConfigurationDecodes() throws {
        let data = try Data(contentsOf: Fixture.repositoryRoot.appendingPathComponent("config/app.config.json"))
        let config = try XCTUnwrap(AppConfig.decode(data))
        XCTAssertEqual(config.app.name, "Exponential")
        XCTAssertEqual(config.app.urlScheme, "earth.exponential.app")
        XCTAssertEqual(config.redirectURI, "earth.exponential.app:/oauth/callback")
        XCTAssertEqual(config.nativeBundleId, "earth.exponential.app.native", "the SwiftUI app is its own App Store record")
        XCTAssertEqual(config.nativeUrlScheme, "earth.exponential.app.native")
        XCTAssertEqual(config.brand.primary, "#F15A28")
        XCTAssertEqual(config.sites.default, "demo")
        let presets = config.presetSites()
        XCTAssertEqual(presets.first?.id, "demo")
        XCTAssertEqual(presets.first?.clientID, "exponential-app")
        XCTAssertEqual(presets.first?.baseURL.absoluteString, "https://demo.exponential.earth")
        XCTAssertTrue(config.modes.editor)
        XCTAssertEqual(config.media.thumbnailAlias, "small")
    }

    func testMissingAndBrokenKeysTakeDefaults() throws {
        let json = #"""
        {"app":{"name":"Acme News","webOrigin":null},"brand":{"primary":"blue"},
         "sites":{"allowUserSites":false,"list":[{"id":"x"},{"id":"acme","name":"Acme","baseUrl":"https://news.acme.test"}]},
         "modes":{"admin":false},"unknown":{"a":1}}
        """#
        let config = try XCTUnwrap(AppConfig.decode(Data(json.utf8)))
        XCTAssertEqual(config.app.name, "Acme News")
        XCTAssertEqual(config.app.shortName, "Acme News")
        XCTAssertNil(config.app.webOrigin)
        XCTAssertEqual(config.app.urlScheme, "earth.exponential.app")
        XCTAssertEqual(config.brand.primary, AppConfig.Brand().primary, "an invalid colour keeps the default")
        XCTAssertFalse(config.sites.allowUserSites)
        XCTAssertEqual(config.sites.list.map(\.id), ["acme"], "a broken entry is skipped, the others stay")
        XCTAssertFalse(config.modes.admin)
        XCTAssertEqual(config.nativeBundleId, "earth.exponential.app.native")
        let apple = try XCTUnwrap(AppConfig.decode(Data(#"{"apple":{"nativeBundleId":"com.acme.news.ios","nativeUrlScheme":"acme-news"}}"#.utf8)))
        XCTAssertEqual(apple.nativeBundleId, "com.acme.news.ios")
        XCTAssertEqual(apple.nativeUrlScheme, "acme-news")
        XCTAssertTrue(config.modes.reader)
    }

    func testBrokenFileFallsBackToExponential() {
        XCTAssertNil(AppConfig.decode(Data("not json".utf8)))
        XCTAssertEqual(AppConfig.load(from: Bundle(for: AppConfigTests.self), resource: "nope"), .exponential)
    }

    func testContrastAdjustment() throws {
        let white = HexColor.white
        let brand = try XCTUnwrap(HexColor(AppConfig.Brand().primary))
        let text = brand.adjusted(toContrast: 4.5, against: white)
        XCTAssertGreaterThanOrEqual(text.contrast(with: white), 4.5, "the brand colour used for text is made accessible")
        let weak = try XCTUnwrap(HexColor("#FFD54F"))
        XCTAssertLessThan(weak.contrast(with: white), 4.5)
        let fixed = weak.adjusted(toContrast: 4.5, against: white)
        XCTAssertGreaterThanOrEqual(fixed.contrast(with: white), 4.5)
        let onDark = brand.adjusted(toContrast: 4.5, against: .darkBackground)
        XCTAssertGreaterThanOrEqual(onDark.contrast(with: .darkBackground), 4.5)
        XCTAssertEqual(HexColor("#0e1116")?.hexString, "#0E1116")
        XCTAssertNil(HexColor("#12345"))
    }
}

final class SiteTests: XCTestCase {
    func testNormalisation() {
        XCTAssertEqual(SiteDescriptor.normalizedBaseURL(from: " Demo.Exponential.Earth/ ")?.absoluteString, "https://demo.exponential.earth")
        XCTAssertEqual(SiteDescriptor.normalizedBaseURL(from: "https://www.example.com/site/?x=1#top")?.absoluteString, "https://www.example.com/site")
        XCTAssertNil(SiteDescriptor.normalizedBaseURL(from: "http://www.example.com"), "http only in debug builds")
        XCTAssertNotNil(SiteDescriptor.normalizedBaseURL(from: "http://localhost:8080", allowHTTP: true))
        XCTAssertNil(SiteDescriptor.normalizedBaseURL(from: "ftp://example.com"))
        XCTAssertNil(SiteDescriptor.normalizedBaseURL(from: "not a url"))
        XCTAssertNil(SiteDescriptor.normalizedBaseURL(from: "intranet"))
    }

    func testPaths() {
        let site = SiteDescriptor(id: "x", name: "X", baseURL: URL(string: "https://www.example.com:8443/site")!)
        XCTAssertEqual(site.apiBasePath, "https://www.example.com:8443/api/content/v1")
        XCTAssertEqual(site.graphQLURL.absoluteString, "https://www.example.com:8443/api/graphql")
        XCTAssertEqual(site.tokenURL.absoluteString, "https://www.example.com:8443/api/auth/v1/oauth/token")
        XCTAssertEqual(site.authorizeURL.absoluteString, "https://www.example.com:8443/site/oauth/authorize")
        XCTAssertEqual(site.operationURL("/access/check").absoluteString, "https://www.example.com:8443/api/content/v1/access/check")
        XCTAssertEqual(site.webURL(for: "about/company")?.absoluteString, "https://www.example.com:8443/site/about/company")
        XCTAssertEqual(site.webURL(for: "https://other.test/x")?.absoluteString, "https://other.test/x")
        XCTAssertTrue(site.isSameSite(URL(string: "https://WWW.example.com/a")!))
        XCTAssertFalse(site.isSameSite(URL(string: "https://example.org/a")!))
    }

    func testSlugs() {
        XCTAssertEqual(SiteDescriptor.slug(for: URL(string: "https://www.Example.com/site")!), "www-example-com-site")
        var state = AppState()
        state.sites = [SiteDescriptor(id: "www-example-com", name: "", baseURL: URL(string: "https://www.example.com")!)]
        XCTAssertEqual(state.uniqueSiteID(for: URL(string: "https://www.example.com")!), "www-example-com-2")
    }
}

final class AppStateTests: XCTestCase {
    func testPresetMergeKeepsUserSitesUnlessLocked() {
        var state = AppState()
        let user = SiteDescriptor(id: "mine", name: "Mine", baseURL: URL(string: "https://mine.test")!)
        let oldPreset = SiteDescriptor(id: "gone", name: "Gone", baseURL: URL(string: "https://gone.test")!, isPreset: true)
        state.sites = [user, oldPreset]
        state.currentSiteID = "gone"
        let preset = SiteDescriptor(id: "demo", name: "Demo", baseURL: URL(string: "https://demo.exponential.earth")!, isPreset: true)
        state.mergePresets([preset], allowUserSites: true, defaultSiteID: "demo")
        XCTAssertEqual(state.sites.map(\.id), ["demo", "mine"])
        XCTAssertEqual(state.currentSiteID, "demo")
        state.mergePresets([preset], allowUserSites: false, defaultSiteID: "demo")
        XCTAssertEqual(state.sites.map(\.id), ["demo"])
    }

    func testRecentSearches() {
        var state = AppState()
        for i in 0..<25 { state.addRecentSearch("query \(i)", site: "s") }
        state.addRecentSearch("Query 3", site: "s")
        state.addRecentSearch("x", site: "s")
        XCTAssertEqual(state.recentSearches["s"]?.count, 20)
        XCTAssertEqual(state.recentSearches["s"]?.first, "Query 3")
        XCTAssertEqual(state.recentSearches["s"]?.filter { $0.lowercased() == "query 3" }.count, 1)
    }

    func testBookmarkToggle() {
        var state = AppState()
        let b = Bookmark(siteID: "s", contentID: 1, locationID: 2, name: "N", classIdentifier: nil)
        state.toggleBookmark(b)
        XCTAssertTrue(state.isBookmarked(site: "s", location: 2))
        state.toggleBookmark(b)
        XCTAssertFalse(state.isBookmarked(site: "s", location: 2))
    }
}

final class ContractDecodingTests: XCTestCase {
    let decoder = ExponentialClientAPIConfiguration().codableHelper.jsonDecoder

    func testRecordedAnswersDecodeWithTheGeneratedModels() throws {
        let version = try decoder.decode(ExponentialClient.Version.self, from: Fixture.data("version"))
        XCTAssertEqual(version.api, 1)
        XCTAssertEqual(version.kernel, "6.0.15stable")
        let root = try decoder.decode(ContentItem.self, from: Fixture.data("resolve_root"))
        XCTAssertEqual(root.location.id, 97)
        let page = try decoder.decode(ContentPage.self, from: Fixture.data("children_root"))
        XCTAssertEqual(page.items.count, 10)
        XCTAssertGreaterThan(page.total, 10)
        let article = try decoder.decode(ContentItem.self, from: Fixture.data("location_article"))
        XCTAssertEqual(article.classIdentifier, "ng_article")
        XCTAssertEqual(article.location.pathString, "/1/2/97/100/105/")
        let search = try decoder.decode(ContentPage.self, from: Fixture.data("search_running"))
        XCTAssertFalse(search.items.isEmpty)
    }

    func testFieldOrderFromTheRawAnswer() throws {
        let keys = JSONFieldOrder.fieldKeys(in: try Fixture.data("location_article"))
        XCTAssertEqual(keys.first, "title")
        XCTAssertTrue(keys.contains("body"))
        XCTAssertLessThan(keys.firstIndex(of: "image")!, keys.firstIndex(of: "body")!)
        XCTAssertEqual(keys.last, "metadata")
        XCTAssertEqual(JSONFieldOrder.fieldKeys(in: Data(#"{"fields":{"a":{"fields":{"x":1}},"b":[1,{"c":2}],"d":"}"}}"#.utf8)), ["a", "b", "d"])
    }
}

final class FieldInterpreterTests: XCTestCase {
    func fields() throws -> [String: JSONValue] {
        let decoder = ExponentialClientAPIConfiguration().codableHelper.jsonDecoder
        return try decoder.decode(ContentItem.self, from: Fixture.data("location_article")).fields
    }

    func testArticleFields() throws {
        let f = try fields()
        guard case .image(let image)? = FieldInterpreter.interpret(f["image"]!) else { return XCTFail("image") }
        XCTAssertEqual(image.width, 1920)
        XCTAssertNotNil(image.variations["original"])
        guard case .richText(let html, let text)? = FieldInterpreter.interpret(f["body"]!) else { return XCTFail("body") }
        XCTAssertTrue(html.contains("<h2>"))
        XCTAssertFalse(text.isEmpty)
        XCTAssertEqual(FieldInterpreter.interpret(f["tags"]!), .tags(["Workout", "Running"]))
        XCTAssertNil(FieldInterpreter.interpret(f["authors"]!), "an empty relation list shows nothing")
        XCTAssertNil(FieldInterpreter.interpret(f["teaser_intro"]!))
        XCTAssertEqual(FieldInterpreter.interpret(f["title"]!), .text("Bodyweight Circuit with Running Pyramid Workout"))
    }

    func testShapes() {
        XCTAssertEqual(FieldInterpreter.interpret(.string("2018-08-22T01:41:00-07:00")), .date(Date(timeIntervalSince1970: 1534927260)))
        XCTAssertEqual(FieldInterpreter.interpret(.bool(true)), .boolean(true))
        XCTAssertEqual(FieldInterpreter.interpret(.int(5), datatype: "ezdate"), .date(Date(timeIntervalSince1970: 5)))
        XCTAssertEqual(FieldInterpreter.interpret(.string("https://exponential.earth")), .link(url: URL(string: "https://exponential.earth")!, label: nil))
        XCTAssertEqual(FieldInterpreter.interpret(.dictionary(["url": .string("https://a.test"), "text": .string("A")])),
                       .link(url: URL(string: "https://a.test")!, label: "A"))
        XCTAssertEqual(FieldInterpreter.interpret(.string("a, b ,c"), datatype: "ezkeyword"), .tags(["a", "b", "c"]))
        XCTAssertNil(FieldInterpreter.interpret(.string("secret"), datatype: "ezuser"))
        let ref: JSONValue = .dictionary(["id": .int(194), "remoteId": .string("r"), "classIdentifier": .string("ng_person"),
                                          "name": .string("Jane"), "mainLocationId": .int(196), "href": .string("h")])
        XCTAssertEqual(FieldInterpreter.interpret(.array([ref])),
                       .relations([.init(id: 194, name: "Jane", classIdentifier: "ng_person", mainLocationID: 196, url: nil)]))
        XCTAssertEqual(FieldInterpreter.interpret(.dictionary(["latitude": .double(52.5), "longitude": .double(13.4), "address": .string("Berlin")])),
                       .location(latitude: 52.5, longitude: 13.4, address: "Berlin"))
    }

    func testTagKeywordFormat() {
        XCTAssertEqual(FieldInterpreter.tagKeywords("37|#Running|#36|#eng-US"), ["Running"])
        XCTAssertEqual(FieldInterpreter.tagKeywords("32|#37|#Workout|#Running|#36|#36|#eng-US|#eng-US"), ["Workout", "Running"])
        XCTAssertEqual(FieldInterpreter.tagKeywords("a|#b"), [])
    }

    func testHumanize() {
        XCTAssertEqual(FieldInterpreter.humanize("full_intro"), "Full intro")
    }
}

final class AppErrorTests: XCTestCase {
    func testProblemAnswers() throws {
        XCTAssertEqual(AppError.from(status: 404, body: try Fixture.data("problem_notfound")), .notFound)
        XCTAssertEqual(AppError.from(status: 403, body: try Fixture.data("problem_forbidden")), .forbidden)
        XCTAssertEqual(AppError.from(status: 404, body: Data(#"{"code":"disabled","status":404}"#.utf8)), .disabled)
        XCTAssertEqual(AppError.from(status: 429, body: nil, headers: ["retry-after": "12"]), .rateLimited(retryAfter: 12))
        XCTAssertEqual(AppError.from(status: 503, body: Data(#"{"requestId":"abc"}"#.utf8)), .server(status: 503, requestID: "abc"))
        XCTAssertEqual(AppError.from(status: 500, body: nil, headers: ["X-Request-Id": "r1"]), .server(status: 500, requestID: "r1"))
        XCTAssertEqual(AppError.from(status: 409, body: Data(#"{"detail":"newer"}"#.utf8)), .conflict(message: "newer"))
    }

    func testClientErrors() {
        XCTAssertEqual(AppError.from(URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(AppError.from(ErrorResponse.error(-1, nil, nil, URLError(.timedOut))), .offline)
        XCTAssertEqual(AppError.from(ErrorResponse.error(401, nil, nil, URLError(.badServerResponse))), .unauthorized)
        XCTAssertTrue(AppError.offline.isRetryable)
        XCTAssertFalse(AppError.forbidden.isRetryable)
        XCTAssertEqual(AppError.notFound.messageKey, "error_notfound_message")
    }
}

/// The shared recorded answers of the repository (contract/fixtures) decode with the generated models, so every
/// platform tests against the same data.
final class SharedFixtureTests: XCTestCase {
    func testContractFixturesDecode() throws {
        let decoder = ExponentialClientAPIConfiguration().codableHelper.jsonDecoder
        let dir = Fixture.repositoryRoot.appendingPathComponent("contract/fixtures")
        let version = try decoder.decode(ExponentialClient.Version.self, from: Data(contentsOf: dir.appendingPathComponent("version.json")))
        XCTAssertEqual(version.api, 1)
        let root = try decoder.decode(ContentItem.self, from: Data(contentsOf: dir.appendingPathComponent("resolve-root.json")))
        let children = try decoder.decode(ContentPage.self, from: Data(contentsOf: dir.appendingPathComponent("children-97.json")))
        XCTAssertEqual(children.items.first?.location.parentId, root.location.id)
        let recipe = try decoder.decode(ContentItem.self, from: Data(contentsOf: dir.appendingPathComponent("location-170.json")))
        let richFields = recipe.fields.values.compactMap { value -> [RichBlock]? in
            if case .richText(let html, _)? = FieldInterpreter.interpret(value) { return RichTextParser.parse(html) }
            return nil
        }
        XCTAssertFalse(richFields.isEmpty)
        XCTAssertTrue(richFields.allSatisfy { !$0.isEmpty })
    }
}

final class BuildInfoTests: XCTestCase {
    func testDecodesTheSpecExampleAndFormatsIt() throws {
        let json = #"{"version":"0.1.0","line":"0.1","branch":"main","commit":"a1b2c3d","tag":"v0.1.0","released":"2026-12-16","buildDate":"2026-12-16T15:04:05Z","contributors":["7x"]}"#
        let info = try JSONDecoder().decode(BuildInfo.self, from: Data(json.utf8))
        XCTAssertEqual(info.branchVersion, "0.1 · main · a1b2c3d")
        XCTAssertTrue(info.isRelease)
        XCTAssertEqual(info.buildYear, 2026)
        XCTAssertEqual(info.components, [])
        XCTAssertEqual(BuildInfo.copyrightLine(startYear: 1998, buildYear: info.buildYear, holder: "Exponential Foundation and 7x"),
                       "Copyright (C) 1998 - 2026 Exponential Foundation and 7x and contributors")
        XCTAssertEqual(BuildInfo.copyrightLine(startYear: 2026, buildYear: 2026, holder: "Acme"), "Copyright (C) 2026 Acme and contributors")
    }

    func testDevelopmentBuildWithoutTag() throws {
        let json = #"{"version":"0.2.0","branch":"apple-app","commit":"abc1234","tag":null,"buildDate":"2027-01-02T03:04:05Z"}"#
        let info = try JSONDecoder().decode(BuildInfo.self, from: Data(json.utf8))
        XCTAssertFalse(info.isRelease)
        XCTAssertEqual(info.line, "0.2")
        XCTAssertEqual(info.released, "2027-01-02")
        let dev = BuildInfo.development(version: "1.2.3", now: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(dev.line, "1.2")
        XCTAssertNil(dev.tag)
        XCTAssertEqual(dev.branchVersion, "1.2")
    }

    func testConfigurationCarriesTheAboutValues() throws {
        let data = try Data(contentsOf: Fixture.repositoryRoot.appendingPathComponent("config/app.config.json"))
        let config = try XCTUnwrap(AppConfig.decode(data))
        XCTAssertEqual(config.app.copyrightHolder, "Exponential Foundation and 7x")
        XCTAssertEqual(config.app.copyrightStartYear, 1998)
        XCTAssertEqual(config.support.websiteUrl, "https://exponential.earth")
        XCTAssertEqual(config.support.docsUrl, "https://doc.exponential.earth")
        XCTAssertNotNil(config.support.forumUrl)
    }
}

final class HelpLinksTests: XCTestCase {
    func testDocumentationComesFirstAndEveryLinkIsThere() throws {
        let data = try Data(contentsOf: Fixture.repositoryRoot.appendingPathComponent("config/app.config.json"))
        let links = HelpLinks(config: try XCTUnwrap(AppConfig.decode(data)))
        XCTAssertEqual(links.documentation.url, "https://doc.exponential.earth")
        XCTAssertEqual(links.documentationHost, "doc.exponential.earth")
        XCTAssertEqual(links.guides.map(\.url), [
            "https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md",
            "https://github.com/se7enxweb/exponential/blob/main/doc/eng-us/headless/authentication.md",
            "https://ezpedia.exponential.earth",
            "https://exponential.earth",
        ])
        XCTAssertEqual(links.tryOnline.map(\.url), ["https://se7enxweb.github.io/exponential-app/", "https://se7enxweb.github.io/exponential-app/web/"])
        for link in [links.documentation] + links.guides + links.tryOnline {
            XCTAssertNotNil(URL(string: link.url)?.host, link.url)
        }
    }

    func testWhiteLabelDocsAddress() {
        var config = AppConfig()
        config.support.docsUrl = "https://help.acme.test"
        XCTAssertEqual(HelpLinks(config: config).documentationHost, "help.acme.test")
    }
}
