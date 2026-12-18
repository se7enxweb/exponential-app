// SPDX-License-Identifier: GPL-2.0-or-later

import XCTest

/// UI tests against the recorded answers of the demo site (the app's -ui-testing mode): never a live server in CI
/// (spec section 19).
final class ExponentialUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ApplePersistenceIgnoreState", "YES"]
    }

    /// Launches the app; on macOS a window is opened with File, New Window when the launch under XCTest leaves none
    /// (state restoration is off for UI tests).
    private func launch() {
        app.launch()
        #if os(macOS)
        if !app.windows.firstMatch.waitForExistence(timeout: 5) {
            app.activate()
            app.typeKey("n", modifierFlags: .command)
        }
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10), "a window")
        #endif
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
        launch()
        let card = app.descendants(matching: .any)["home.card.100"]
        XCTAssertTrue(card.waitForExistence(timeout: 40), "the first child of the demo root (Fitness) is shown")
    }

    func testSearchOpensAnArticle() {
        launch()
        open("Search")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "search field")
        field.click_or_tap()
        field.typeText("running")
        let result = app.descendants(matching: .any)["search.row.105"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 20), "search result")
        result.click_or_tap()
        let title = app.descendants(matching: .any)["content.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "content title")
        XCTAssertTrue(app.descendants(matching: .any)["field.body"].waitForExistence(timeout: 5), "body field")
    }

    func testWelcomeWithoutSites() {
        app.launchArguments.append("-no-sites")
        launch()
        XCTAssertTrue(app.descendants(matching: .any)["welcome.addSite"].waitForExistence(timeout: 10))
    }

    func testSettingsListsTheDemoSite() {
        launch()
        open("Settings")
        XCTAssertTrue(app.descendants(matching: .any)["settings.site.demo"].firstMatch.waitForExistence(timeout: 10), "the demo site in Settings")
        let docs = app.descendants(matching: .any)["help.docs"].firstMatch
        for _ in 0..<6 where !docs.exists {
            #if os(iOS)
            app.swipeUp()
            #endif
        }
        XCTAssertTrue(docs.waitForExistence(timeout: 5), "doc.exponential.earth in Settings, Help & Documentation")
    }

    /// S2: About from Settings (iOS) or the application menu (macOS), with version, copyright and the license text.
    func testAboutShowsVersionCopyrightAndLicense() {
        launch()
        #if os(macOS)
        app.menuBars.menuBarItems["Exponential"].click()
        app.menuItems["About Exponential"].click()
        #else
        open("Settings")
        let about = app.descendants(matching: .any)["settings.about"].firstMatch
        for _ in 0..<8 where !about.exists || !about.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(about.waitForExistence(timeout: 10), "About in Settings")
        about.tap()
        #endif
        XCTAssertTrue(app.descendants(matching: .any)["about.version"].waitForExistence(timeout: 10), "version block")
        XCTAssertTrue(app.descendants(matching: .any)["help.docs"].firstMatch.waitForExistence(timeout: 5), "doc.exponential.earth in About")
        XCTAssertTrue(app.descendants(matching: .any)["help.help_headless_guide_link"].firstMatch.exists, "headless guide in About")
        let copyright = app.descendants(matching: .any)["about.copyright"].firstMatch
        let aboutList = app.descendants(matching: .any)["about.list"].firstMatch
        #if os(iOS)
        for _ in 0..<8 where !copyright.exists || !copyright.isHittable {
            app.swipeUp()
        }
        #else
        _ = aboutList
        #endif
        XCTAssertTrue(copyright.waitForExistence(timeout: 5), "copyright")
        let copyrightText = copyright.label.isEmpty ? (copyright.value as? String ?? "") : copyright.label
        XCTAssertTrue(copyrightText.hasPrefix("Copyright (C) 1998 - "), "copyright line: \(copyrightText)")
        let license = app.descendants(matching: .any)["about.license"]
        #if os(iOS)
        // the list is lazy: the link exists only once it is scrolled near the screen
        for _ in 0..<10 where !license.exists {
            app.swipeUp()
        }
        #endif
        XCTAssertTrue(license.waitForExistence(timeout: 5), "license link")
        let list = app.descendants(matching: .any)["about.list"].firstMatch
        for _ in 0..<8 where !license.isHittable {
            #if os(iOS)
            app.swipeUp()
            #else
            list.scroll(byDeltaX: 0, deltaY: -200)
            #endif
        }
        XCTAssertTrue(license.isHittable, "license link reachable")
        license.click_or_tap()
        let text = app.descendants(matching: .any)["about.license.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 10), "license text")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'GNU GENERAL PUBLIC LICENSE' OR value CONTAINS 'GNU GENERAL PUBLIC LICENSE'")).firstMatch.exists,
                      "GPL text shown")
        #if os(macOS)
        app.typeKey("w", modifierFlags: .command) // close the About window, so the next test starts with the main window only
        #endif
    }

    /// Spec 3.3: a deep link of the app's own scheme opens its screen (handed over at launch, as onOpenURL does).
    func testDeepLinkOpensContent() {
        app.launchArguments += ["-open-url", "earth.exponential.app.native:/location/105"]
        launch()
        XCTAssertTrue(app.descendants(matching: .any)["content.title"].waitForExistence(timeout: 20), "R3 from /location/105")
    }

    func testDeepLinkOpensAbout() {
        app.launchArguments += ["-open-url", "earth.exponential.app.native:/about"]
        launch()
        XCTAssertTrue(app.descendants(matching: .any)["about.version"].waitForExistence(timeout: 20), "S2 from /about")
        #if os(macOS)
        app.typeKey("w", modifierFlags: .command)
        #endif
    }

    #if os(macOS)
    /// The Help menu offers the documentation (⌘?).
    func testHelpMenuOffersTheDocumentation() {
        launch()
        app.menuBars.menuBarItems["Help"].click()
        XCTAssertTrue(app.menuItems["Exponential Documentation"].waitForExistence(timeout: 5), "Help, Exponential Documentation")
        app.typeKey(.escape, modifierFlags: [])
    }
    #else
    /// The overflow menu of the phone offers the documentation.
    func testOverflowMenuOffersTheDocumentation() {
        launch()
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let menu = app.descendants(matching: .any)["help.menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "help menu")
        menu.tap()
        XCTAssertTrue(app.buttons["Exponential Documentation"].waitForExistence(timeout: 5), "Exponential Documentation in the menu")
    }
    #endif

    /// Screenshots for the store listing (fastlane/screenshots); kept as attachments of the test run.
    func testScreenshots() {
        launch()
        XCTAssertTrue(app.descendants(matching: .any)["home.card.100"].waitForExistence(timeout: 40), "home")
        snapshot("01-home")
        open("Search")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "search field")
        field.click_or_tap()
        field.typeText("running")
        let result = app.descendants(matching: .any)["search.row.105"].firstMatch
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
