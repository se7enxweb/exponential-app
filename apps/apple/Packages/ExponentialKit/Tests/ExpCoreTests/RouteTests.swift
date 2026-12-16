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
        XCTAssertEqual(route("earth.exponential.app:/browse/97"), .browse(locationID: 97))
        XCTAssertEqual(route("earth.exponential.app://browse/97"), .browse(locationID: 97), "host form")
        XCTAssertEqual(route("earth.exponential.app:/content/103"), .content(contentID: 103))
        XCTAssertEqual(route("earth.exponential.app:/location/105"), .location(locationID: 105))
        XCTAssertEqual(route("earth.exponential.app:/path/fitness/running"), .path("/fitness/running"))
        XCTAssertEqual(route("earth.exponential.app:/search?q=run&classes=ng_article,ng_blog_post"), .search(query: "run", classes: ["ng_article", "ng_blog_post"]))
        XCTAssertEqual(route("earth.exponential.app:/saved"), .saved)
        XCTAssertEqual(route("earth.exponential.app:/edit/drafts"), .drafts)
        XCTAssertEqual(route("earth.exponential.app:/edit/new?parent=2&class=folder"), .newContent(parentLocationID: 2, classIdentifier: "folder"))
        XCTAssertEqual(route("earth.exponential.app:/edit/57/3?language=ger-DE"), .edit(contentID: 57, version: 3, language: "ger-DE"))
        XCTAssertEqual(route("earth.exponential.app:/edit/57/versions"), .versions(contentID: 57))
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
        let routes: [Route] = [.home, .site("demo"), .browse(locationID: 2), .content(contentID: 5), .location(locationID: 9),
                               .path("/a/b"), .search(query: "x y", classes: ["article"]), .saved, .drafts,
                               .newContent(parentLocationID: 2, classIdentifier: "folder"), .edit(contentID: 1, version: 2, language: nil),
                               .versions(contentID: 1), .admin(.users), .admin(nil), .settings]
        for r in routes {
            XCTAssertEqual(route("earth.exponential.app:" + r.path), r, r.path)
        }
        XCTAssertEqual(Route.edit(contentID: 1, version: nil, language: nil).mode, .editor)
        XCTAssertEqual(Route.admin(nil).mode, .admin)
        XCTAssertEqual(Route.browse(locationID: 1).mode, .reader)
    }
}
