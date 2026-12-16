// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import XCTest
@testable import ExpUI

/// Spec section 13: every string from the catalog, English and German complete, placeholders alike.
final class LocalizationTests: XCTestCase {
    static var packageRoot: URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        return url
    }

    func strings(_ lang: String) throws -> [String: String] {
        let url = Self.packageRoot.appendingPathComponent("Sources/ExpUI/Resources/\(lang).lproj/Localizable.strings")
        let text = try String(contentsOf: url, encoding: .utf8)
        var result: [String: String] = [:]
        let pattern = try NSRegularExpression(pattern: #"^"([a-z0-9_]+)" = "((?:[^"\\]|\\.)*)";$"#, options: [.anchorsMatchLines])
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let key = String(text[Range(match.range(at: 1), in: text)!])
            let value = String(text[Range(match.range(at: 2), in: text)!])
            XCTAssertNil(result[key], "duplicate key \(key) in \(lang)")
            result[key] = value
        }
        return result
    }

    func placeholders(_ s: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: #"%(\d\$)?[@dfs]"#)
        return regex.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }.sorted()
    }

    func testEnglishAndGermanHaveTheSameKeysAndPlaceholders() throws {
        let en = try strings("en"), de = try strings("de")
        XCTAssertGreaterThan(en.count, 100)
        XCTAssertEqual(Set(en.keys), Set(de.keys))
        for (key, value) in en {
            XCTAssertEqual(placeholders(value), placeholders(de[key] ?? ""), key)
            XCTAssertFalse((de[key] ?? "").isEmpty, key)
        }
    }

    func testEveryKeyTheCodeUsesExists() throws {
        let en = try strings("en")
        let sources = Self.packageRoot.appendingPathComponent("Sources")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" } ?? []
        let regex = try NSRegularExpression(pattern: #"(?:L10n\.t\(|return )"([a-z][a-z0-9]*_[a-z0-9_]+)""#)
        var used = Set<String>()
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                used.insert(String(text[Range(m.range(at: 1), in: text)!]))
            }
        }
        // keys built at run time
        for section in ["home", "browse", "search", "saved", "drafts", "create", "media", "dashboard", "approvals", "notifications", "users", "cache", "system", "settings"] { used.insert("nav_\(section)_tab") }
        for mode in ["reader", "editor", "admin"] { used.insert("mode_\(mode)_name") }
        for sort in ["location", "name", "published"] { used.insert("browse_sort_\(sort)_option") }
        for key in ["help_docs_link", "help_headless_guide_link", "help_oauth_guide_link", "help_try_demo_link", "help_try_webapp_link",
                    "help_docs_heading", "settings_help_heading"] { used.insert(key) }
        for tool in ["heading", "bold", "italic", "link", "bullets", "numbers", "quote"] { used.insert("editor_rt_\(tool)") }
        XCTAssertGreaterThan(used.count, 80)
        for key in used.sorted() {
            XCTAssertNotNil(en[key], "missing string \(key)")
        }
    }

    func testGermanUsesTheFormalSie() throws {
        let de = try strings("de")
        for (key, value) in de {
            let words = value.lowercased().split { !$0.isLetter }
            XCTAssertFalse(words.contains("du") || words.contains("dein") || words.contains("deine"), key)
        }
    }

    func testLookupReturnsTheCatalogValue() {
        XCTAssertEqual(L10n.t("common_yes"), "Yes")
        XCTAssertEqual(L10n.t("content_meta_line", "Article", "1 May 2026"), "Article · 1 May 2026")
    }
}
