// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import XCTest
@testable import ExpCore

final class RouteTests: XCTestCase {
    let scheme = "earth.exponential.app"

    func route(_ s: String) -> Route? { Route.parse(URL(string: s)!, scheme: scheme) }

    func testSpecRoutes() {
        XCTAssertEqual(route("earth.exponential.app:/"), .home)
        XCTAssertEqual(route("earth.exponential.app:/s/demo"), .site("demo"))
        XCTAssertEqual(route("earth.exponential.app:/browse"), .browse(locationID: nil), "the site's root")
        XCTAssertEqual(route("earth.exponential.app:/browse/97"), .browse(locationID: 97))
        XCTAssertEqual(route("earth.exponential.app://browse/97"), .browse(locationID: 97), "host form")
        XCTAssertEqual(route("earth.exponential.app:/content/103"), .content(contentID: 103))
        XCTAssertEqual(route("earth.exponential.app:/location/105"), .location(locationID: 105))
        XCTAssertEqual(route("earth.exponential.app:/path/fitness/running"), .path("/fitness/running"))
        XCTAssertEqual(route("earth.exponential.app:/search?q=run&classes=ng_article,ng_blog_post"), .search(query: "run", classes: ["ng_article", "ng_blog_post"]))
        XCTAssertEqual(route("earth.exponential.app:/saved"), .saved)
        XCTAssertEqual(route("earth.exponential.app:/edit/drafts"), .drafts)
        XCTAssertEqual(route("earth.exponential.app:/edit/new?parent=2&class=folder"), .newContent(parentLocationID: 2, classIdentifier: "folder"))
        XCTAssertEqual(route("earth.exponential.app:/edit/media"), .media)
        XCTAssertEqual(route("earth.exponential.app:/edit/57/3?language=ger-DE"), .edit(contentID: 57, version: 3, language: "ger-DE"))
        XCTAssertEqual(route("earth.exponential.app:/edit/57/current?language=ger-DE"), .editCurrent(contentID: 57, language: "ger-DE"))
        XCTAssertEqual(route("earth.exponential.app:/edit/57/current"), .editCurrent(contentID: 57, language: nil))
        XCTAssertEqual(route("earth.exponential.app:/edit/57/versions"), .object(contentID: 57, tab: .versions))
        XCTAssertEqual(route("earth.exponential.app:/edit/57/locations"), .object(contentID: 57, tab: .locations))
        XCTAssertEqual(route("earth.exponential.app:/edit/57/translations"), .object(contentID: 57, tab: .translations))
        XCTAssertNil(route("earth.exponential.app:/edit/57"), "an edit route names a version, current or a tab")
        XCTAssertNil(route("earth.exponential.app:/edit/57/history"))
        XCTAssertEqual(route("earth.exponential.app:/signin"), .signIn)
        XCTAssertEqual(route("earth.exponential.app:/about"), .about)
        XCTAssertEqual(route("earth.exponential.app:/add-site?url=https%3A%2F%2Fwww.example.com%2Fsite"), .addSite(url: "https://www.example.com/site"))
        XCTAssertEqual(route("earth.exponential.app:/add-site"), .addSite(url: nil))
        XCTAssertEqual(route("earth.exponential.app:/admin"), .admin(nil))
        XCTAssertEqual(route("earth.exponential.app:/admin/cache"), .admin(.cache))
        XCTAssertEqual(route("earth.exponential.app:/settings"), .settings)
        XCTAssertEqual(route("earth.exponential.app:/oauth/callback?code=x&state=y"), .oauthCallback)
        XCTAssertNil(route("https://demo.exponential.earth/browse/97"), "another scheme")
        let both = ["earth.exponential.app.native", "earth.exponential.app"]
        XCTAssertEqual(Route.parse(URL(string: "earth.exponential.app.native:/saved")!, schemes: both), .saved)
        XCTAssertEqual(Route.parse(URL(string: "earth.exponential.app:/saved")!, schemes: both), .saved)
        XCTAssertNil(route("earth.exponential.app:/browse/abc"))
        XCTAssertNil(route("earth.exponential.app:/admin/unknown"))
    }

    func testPathsRoundTrip() {
        let routes: [Route] = [.home, .site("demo"), .browse(locationID: nil), .browse(locationID: 2), .content(contentID: 5),
                               .location(locationID: 9), .path("/a/b"), .search(query: "x y", classes: ["article"]), .saved, .drafts,
                               .newContent(parentLocationID: 2, classIdentifier: "folder"), .media,
                               .edit(contentID: 1, version: 2, language: nil), .edit(contentID: 1, version: 2, language: "eng-GB"),
                               .editCurrent(contentID: 1, language: nil), .editCurrent(contentID: 1, language: "ger-DE"),
                               .object(contentID: 1, tab: .locations), .object(contentID: 1, tab: .translations),
                               .object(contentID: 1, tab: .versions), .admin(.users), .admin(nil), .settings, .signIn, .about,
                               .addSite(url: nil), .addSite(url: "https://demo.exponential.earth/?a=1&b=2")]
        for r in routes {
            XCTAssertEqual(route("earth.exponential.app:" + r.path), r, r.path)
        }
        XCTAssertEqual(Route.editCurrent(contentID: 1, language: nil).mode, .editor)
        XCTAssertEqual(Route.object(contentID: 1, tab: .versions).mode, .editor)
        XCTAssertEqual(Route.media.mode, .editor)
        XCTAssertNil(Route.signIn.mode)
        XCTAssertNil(Route.addSite(url: nil).mode)
        XCTAssertEqual(Route.admin(nil).mode, .admin)
        XCTAssertEqual(Route.browse(locationID: 1).mode, .reader)
    }
}
