// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import XCTest
@testable import ExpCore

final class RichTextMarkupTests: XCTestCase {
    func testMarkupToHTML() {
        let markup = """
        ## Getting started

        Run **every** day, *slowly*, see [the plan](https://exponential.earth/plan) & more.
        Second line

        - One
        - Two

        1. First
        2. Second

        > Quoted
        """
        XCTAssertEqual(RichTextMarkup.html(fromMarkup: markup), """
        <h2>Getting started</h2>
        <p>Run <strong>every</strong> day, <em>slowly</em>, see <a href="https://exponential.earth/plan">the plan</a> &amp; more.<br/>Second line</p>
        <ul><li>One</li><li>Two</li></ul>
        <ol><li>First</li><li>Second</li></ol>
        <blockquote><p>Quoted</p></blockquote>
        """)
    }

    func testScriptLinksAndTagsAreNeutralised() {
        XCTAssertEqual(RichTextMarkup.html(fromMarkup: "[x](javascript:alert(1)) <b>y</b>"), "<p>x) &lt;b&gt;y&lt;/b&gt;</p>")
    }

    func testRoundTripThroughTheStoredHTML() {
        let html = "<h3>Title</h3><p>Hello <strong>bold</strong> <a href=\"/a\">link</a></p><ul><li>One</li><li>Two</li></ul>"
        let markup = RichTextMarkup.markup(fromHTML: html)
        XCTAssertEqual(markup, "### Title\n\nHello **bold** [link](/a)\n\n- One\n- Two")
        XCTAssertEqual(RichTextParser.parse(RichTextMarkup.html(fromMarkup: markup)), RichTextParser.parse(html))
    }
}
