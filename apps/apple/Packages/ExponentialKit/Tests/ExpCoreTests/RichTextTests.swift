// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import XCTest
import ExponentialClient
@testable import ExpCore

final class RichTextTests: XCTestCase {
    func testParagraphsHeadingsAndInlineStyles() {
        let blocks = RichTextParser.parse("<h2>Title &amp; more</h2>\n<p>Hello <strong>bold</strong> and <em>it<b>alic</b></em>, <a href=\"/about\">link</a>.</p>")
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[0], .heading(level: 2, [RichInline("Title & more")]))
        guard case .paragraph(let inlines) = blocks[1] else { return XCTFail() }
        XCTAssertEqual(inlines.plainText, "Hello bold and italic, link.")
        XCTAssertEqual(inlines.first { $0.text == "bold" }?.style, .bold)
        XCTAssertEqual(inlines.first { $0.text == "alic" }?.style, [.italic, .bold])
        XCTAssertEqual(inlines.first { $0.text == "link" }?.link, "/about")
    }

    func testListsQuotesCodeRule() {
        let blocks = RichTextParser.parse("<ul><li>One</li><li>Two <i>x</i></li></ul><ol><li><p>A</p></li></ol><blockquote><p>Q</p></blockquote><pre>let a = 1\n  b</pre><hr/>")
        XCTAssertEqual(blocks.count, 5)
        guard case .list(false, let items) = blocks[0] else { return XCTFail("ul") }
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0], [.paragraph([RichInline("One")])])
        guard case .list(true, let ordered) = blocks[1] else { return XCTFail("ol") }
        XCTAssertEqual(ordered, [[.paragraph([RichInline("A")])]])
        XCTAssertEqual(blocks[2], .quote([.paragraph([RichInline("Q")])]))
        XCTAssertEqual(blocks[3], .code("let a = 1\n  b"))
        XCTAssertEqual(blocks[4], .rule)
    }

    func testFiguresAndTables() {
        let html = """
        <div class="embed"><figure class="image-wrapper"><img src="/var/a.jpg" alt="Running" loading="lazy" />
        <figcaption>A <b>run</b></figcaption></figure></div>
        <table><thead><tr><th>Day</th><th>Km</th></tr></thead><tbody><tr><td>Mon</td><td>5</td></tr></tbody></table>
        """
        let blocks = RichTextParser.parse(html)
        XCTAssertEqual(blocks.first, .image(src: "/var/a.jpg", alt: "Running", caption: [RichInline("A "), RichInline("run", style: .bold)]))
        guard case .table(let rows, let header) = blocks.last else { return XCTFail("table") }
        XCTAssertEqual(header, 1)
        XCTAssertEqual(rows.map { $0.map(\.plainText) }, [["Day", "Km"], ["Mon", "5"]])
    }

    func testUnknownTagsKeepTextAndScriptsAreDropped() {
        let blocks = RichTextParser.parse("<custom-tag>Kept <span class=x>text</span></custom-tag><script>alert(1)</script><!-- note --><p>End&nbsp;&#8211;&#x2014;</p>")
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[0], .paragraph([RichInline("Kept text")]))
        XCTAssertEqual(blocks[1], .paragraph([RichInline("End\u{00A0}–—")]))
    }

    func testLineBreaksAndWhitespace() {
        let blocks = RichTextParser.parse("<p>  One\n   line<br/>Two  </p>")
        XCTAssertEqual(blocks, [.paragraph([RichInline("One line"), RichInline("\n"), RichInline("Two")])])
    }

    func testRecordedArticleBody() throws {
        let decoder = ExponentialClientAPIConfiguration().codableHelper.jsonDecoder
        let article = try decoder.decode(ContentItem.self, from: Fixture.data("location_article"))
        guard case .richText(let html, _)? = FieldInterpreter.interpret(article.fieldMap["body"]!) else { return XCTFail() }
        let blocks = RichTextParser.parse(html)
        XCTAssertEqual(blocks.first, .heading(level: 2, [RichInline("Bodyweight Circuit with Running Pyramid Workout")]))
        XCTAssertTrue(blocks.contains { if case .image(let src, "Running", _) = $0 { return src.hasSuffix(".jpg") }; return false })
        XCTAssertTrue(blocks.contains { if case .list(false, let items) = $0 { return items.count == 7 }; return false })
    }
}
