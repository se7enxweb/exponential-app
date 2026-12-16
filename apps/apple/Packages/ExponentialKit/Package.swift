// swift-tools-version:6.0
// SPDX-License-Identifier: GPL-2.0-or-later
//
// ExponentialKit: everything of the Apple app that is not the app target itself.
//
// ExpCore is Foundation only (sites, white-label configuration, OAuth PKCE, tokens, the content service and its
// offline cache, field interpretation) and builds and tests on Linux too. ExpUI is the SwiftUI layer (design tokens,
// components, screens); its files are guarded with canImport(SwiftUI), so the package still builds on Linux.

import PackageDescription

let package = Package(
    name: "ExponentialKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "ExpCore", targets: ["ExpCore"]),
        .library(name: "ExpUI", targets: ["ExpUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/se7enxweb/exponentialcms-client-swift.git", from: "0.0.2"),
    ],
    targets: [
        .target(
            name: "ExpCore",
            dependencies: [
                .product(name: "ExponentialClient", package: "exponentialcms-client-swift"),
            ],
            resources: [.copy("Resources/graphql")]
        ),
        .target(
            name: "ExpUI",
            dependencies: ["ExpCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "ExpCoreTests",
            dependencies: ["ExpCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "ExpUITests",
            dependencies: ["ExpUI", "ExpCore"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
