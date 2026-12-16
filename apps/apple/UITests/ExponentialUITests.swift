// SPDX-License-Identifier: GPL-2.0-or-later

import XCTest

/// UI tests against the recorded answers of the demo site (the app's -ui-testing mode): never a live server in CI
/// (spec section 19).
final class ExponentialUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    }

    private func open(_ section: String) {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            let tab = app.tabBars.buttons[section]
            XCTAssertTrue(tab.waitForExistence(timeout: 10), "tab \(section)")
            tab.tap()
            return
        }
        #endif
        let item = app.descendants(matching: .any)["sidebar.\(section.lowercased())"]
        XCTAssertTrue(item.waitForExistence(timeout: 10), "sidebar \(section)")
        item.click_or_tap()
    }

    func testHomeShowsTheChildrenOfTheRoot() {
        app.launch()
        let card = app.descendants(matching: .any)["home.card.100"]
        XCTAssertTrue(card.waitForExistence(timeout: 40), "the first child of the demo root (Fitness) is shown")
    }

    func testSearchOpensAnArticle() {
        app.launch()
        open("Search")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.click_or_tap()
        field.typeText("running")
        let result = app.staticTexts["Bodyweight Circuit with Running Pyramid Workout"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.click_or_tap()
        let title = app.descendants(matching: .any)["content.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["field.body"].waitForExistence(timeout: 5))
    }

    func testWelcomeWithoutSites() {
        app.launchArguments.append("-no-sites")
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["welcome.addSite"].waitForExistence(timeout: 10))
    }

    func testSettingsListsTheDemoSite() {
        app.launch()
        open("Settings")
        XCTAssertTrue(app.staticTexts["Exponential Demo"].firstMatch.waitForExistence(timeout: 10))
    }

    /// Screenshots for the store listing (fastlane/screenshots); kept as attachments of the test run.
    func testScreenshots() {
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["home.card.100"].waitForExistence(timeout: 40), "home")
        snapshot("01-home")
        open("Search")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "search field")
        field.click_or_tap()
        field.typeText("running")
        let result = app.staticTexts["Bodyweight Circuit with Running Pyramid Workout"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 20), "search result")
        snapshot("02-search")
        result.click_or_tap()
        XCTAssertTrue(app.descendants(matching: .any)["content.title"].waitForExistence(timeout: 20), "content")
        sleep(2)
        snapshot("03-content")
    }

    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension XCUIElement {
    /// tap on iOS, click on macOS
    func click_or_tap() {
        #if os(macOS)
        click()
        #else
        tap()
        #endif
    }
}
