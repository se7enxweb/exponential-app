// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// The white-label configuration (spec section 14): `config/app.config.json` of the repository, copied into the app
/// bundle at build time. Unknown keys are ignored and missing keys take the Exponential defaults, so a broken or
/// partial file never stops the app from starting.
public struct AppConfig: Codable, Hashable, Sendable {
    public struct App: Codable, Hashable, Sendable {
        public var name: String = "Exponential"
        public var shortName: String = "Exponential"
        public var bundleId: String = "earth.exponential.app"
        public var urlScheme: String = "earth.exponential.app"
        public var webOrigin: String? = "https://app.exponential.earth"
        public var supportUrl: String? = "https://exponential.earth/support"
        public var privacyUrl: String? = "https://exponential.earth/privacy"
        public var sourceUrl: String? = "https://github.com/se7enxweb/exponential-app"
        public var copyrightHolder: String = "Exponential Foundation and 7x"
        public var copyrightStartYear: Int = 1998
        public init() {}
    }

    /// Where people get help (spec S2, `support.*`).
    public struct Support: Codable, Hashable, Sendable {
        public var forumUrl: String? = "https://share.exponential.earth"
        public var wikiUrl: String? = "https://ezpedia.exponential.earth"
        public var issuesUrl: String? = "https://github.com/se7enxweb/exponential-app/issues"
        public var commercialUrl: String? = "https://se7enx.com"
        public var websiteUrl: String? = "https://exponential.earth"
        public var docsUrl: String? = "https://doc.exponential.earth"
        public init() {}
    }

    public struct Brand: Codable, Hashable, Sendable {
        public var primary: String = "#F15A28"
        public var secondary: String = "#1F5FD6"
        public var logo: String?
        public var logoDark: String?
        public var appIcon: String?
        public var fontFamily: String?
        public init() {}
    }

    public struct SiteEntry: Codable, Hashable, Sendable {
        public struct OAuth: Codable, Hashable, Sendable {
            public var clientId: String?
        }
        public var id: String
        public var name: String
        public var baseUrl: String
        public var siteaccess: String?
        public var oauth: OAuth?

        public init(id: String, name: String, baseUrl: String, siteaccess: String? = nil, clientId: String? = nil) {
            self.id = id
            self.name = name
            self.baseUrl = baseUrl
            self.siteaccess = siteaccess
            self.oauth = clientId.map { OAuth(clientId: $0) }
        }
    }

    public struct Sites: Codable, Hashable, Sendable {
        public var `default`: String?
        public var allowUserSites: Bool = true
        public var list: [SiteEntry] = []
        public init() {}
    }

    public struct Modes: Codable, Hashable, Sendable {
        public var reader: Bool = true
        public var editor: Bool = true
        public var admin: Bool = true
        public init() {}
    }

    public struct Features: Codable, Hashable, Sendable {
        public var offline: Bool = true
        public var bookmarks: Bool = true
        public var share: Bool = true
        public var requireAltText: Bool = true
        public init() {}
    }

    public struct Media: Codable, Hashable, Sendable {
        public var defaultParentLocationId: Int?
        public var imageAlias: String = "large"
        public var thumbnailAlias: String = "small"
        public init() {}
    }

    /// The native Apple app's own store identity (spec section 14, `apple`): the SwiftUI app is a second App Store
    /// record next to the Flutter app, so it needs its own bundle id; its deep links use their own scheme so the two
    /// apps never claim the same links. Sign-in keeps `app.urlScheme`: the redirect URI registered on the sites.
    public struct Apple: Codable, Hashable, Sendable {
        public var nativeBundleId: String?
        public var nativeUrlScheme: String?
        public init() {}
    }

    public var app = App()
    public var apple = Apple()
    public var support = Support()
    public var brand = Brand()
    public var sites = Sites()
    public var modes = Modes()
    public var features = Features()
    public var media = Media()
    public var locales: [String] = ["en", "de"]
    public var defaultLocale: String = "en"

    public init() {}

    public static let exponential = AppConfig()

    /// Spec section 6: native apps redirect to `{scheme}:/oauth/callback`.
    public var redirectURI: String { "\(app.urlScheme):/oauth/callback" }

    /// The bundle id of the native Apple app: `apple.nativeBundleId`, else `app.bundleId` + ".native".
    public var nativeBundleId: String { apple.nativeBundleId ?? app.bundleId + ".native" }

    /// The deep-link scheme of the native Apple app: `apple.nativeUrlScheme`, else `app.urlScheme` + ".native".
    public var nativeUrlScheme: String { apple.nativeUrlScheme ?? app.urlScheme + ".native" }

    /// The scopes the app asks for at sign-in (spec gap G2 d).
    public var oauthScopes: String { "read edit publish remove" }

    /// The preset sites of the configuration that are usable (https, a valid address).
    public func presetSites() -> [SiteDescriptor] {
        sites.list.compactMap { entry in
            guard let url = SiteDescriptor.normalizedBaseURL(from: entry.baseUrl) else { return nil }
            return SiteDescriptor(id: entry.id, name: entry.name, baseURL: url, siteaccess: entry.siteaccess,
                                  clientID: entry.oauth?.clientId ?? SiteDescriptor.defaultClientID, isPreset: true)
        }
    }

    public static func load(from bundle: Bundle = .main, resource: String = "app.config") -> AppConfig {
        guard let url = bundle.url(forResource: resource, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return .exponential }
        return decode(data) ?? .exponential
    }

    public static func decode(_ data: Data) -> AppConfig? {
        try? JSONDecoder().decode(AppConfig.self, from: data)
    }
}

// Lenient decoding: every key optional, defaults from the property initialisers.
extension AppConfig {
    private enum CodingKeys: String, CodingKey { case app, apple, support, brand, sites, modes, features, media, locales, defaultLocale }

    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        app = (try? c.decodeIfPresent(App.self, forKey: .app)) ?? app
        apple = (try? c.decodeIfPresent(Apple.self, forKey: .apple)) ?? apple
        support = (try? c.decodeIfPresent(Support.self, forKey: .support)) ?? support
        brand = (try? c.decodeIfPresent(Brand.self, forKey: .brand)) ?? brand
        sites = (try? c.decodeIfPresent(Sites.self, forKey: .sites)) ?? sites
        modes = (try? c.decodeIfPresent(Modes.self, forKey: .modes)) ?? modes
        features = (try? c.decodeIfPresent(Features.self, forKey: .features)) ?? features
        media = (try? c.decodeIfPresent(Media.self, forKey: .media)) ?? media
        locales = (try? c.decodeIfPresent([String].self, forKey: .locales)) ?? locales
        defaultLocale = (try? c.decodeIfPresent(String.self, forKey: .defaultLocale)) ?? defaultLocale
    }
}

extension AppConfig.App {
    private enum CodingKeys: String, CodingKey {
        case name, shortName, bundleId, urlScheme, webOrigin, supportUrl, privacyUrl, sourceUrl, copyrightHolder, copyrightStartYear
    }
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? name
        shortName = (try? c.decodeIfPresent(String.self, forKey: .shortName)) ?? name
        bundleId = (try? c.decodeIfPresent(String.self, forKey: .bundleId)) ?? bundleId
        urlScheme = (try? c.decodeIfPresent(String.self, forKey: .urlScheme)) ?? urlScheme
        if c.contains(.webOrigin) { webOrigin = try? c.decodeIfPresent(String.self, forKey: .webOrigin) }
        if c.contains(.supportUrl) { supportUrl = try? c.decodeIfPresent(String.self, forKey: .supportUrl) }
        if c.contains(.privacyUrl) { privacyUrl = try? c.decodeIfPresent(String.self, forKey: .privacyUrl) }
        if c.contains(.sourceUrl) { sourceUrl = try? c.decodeIfPresent(String.self, forKey: .sourceUrl) }
        copyrightHolder = (try? c.decodeIfPresent(String.self, forKey: .copyrightHolder)) ?? copyrightHolder
        copyrightStartYear = (try? c.decodeIfPresent(Int.self, forKey: .copyrightStartYear)) ?? copyrightStartYear
    }
}

extension AppConfig.Support {
    private enum CodingKeys: String, CodingKey { case forumUrl, wikiUrl, issuesUrl, commercialUrl, websiteUrl, docsUrl }
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if c.contains(.forumUrl) { forumUrl = try? c.decodeIfPresent(String.self, forKey: .forumUrl) }
        if c.contains(.wikiUrl) { wikiUrl = try? c.decodeIfPresent(String.self, forKey: .wikiUrl) }
        if c.contains(.issuesUrl) { issuesUrl = try? c.decodeIfPresent(String.self, forKey: .issuesUrl) }
        if c.contains(.commercialUrl) { commercialUrl = try? c.decodeIfPresent(String.self, forKey: .commercialUrl) }
        if c.contains(.websiteUrl) { websiteUrl = try? c.decodeIfPresent(String.self, forKey: .websiteUrl) }
        if c.contains(.docsUrl) { docsUrl = try? c.decodeIfPresent(String.self, forKey: .docsUrl) }
    }
}

extension AppConfig.Brand {
    private enum CodingKeys: String, CodingKey { case primary, secondary, logo, logoDark, appIcon, fontFamily }
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let p = try? c.decodeIfPresent(String.self, forKey: .primary), HexColor(p) != nil { primary = p }
        if let s = try? c.decodeIfPresent(String.self, forKey: .secondary), HexColor(s) != nil { secondary = s }
        logo = try? c.decodeIfPresent(String.self, forKey: .logo)
        logoDark = try? c.decodeIfPresent(String.self, forKey: .logoDark)
        appIcon = try? c.decodeIfPresent(String.self, forKey: .appIcon)
        fontFamily = try? c.decodeIfPresent(String.self, forKey: .fontFamily)
    }
}

extension AppConfig.Sites {
    private enum CodingKeys: String, CodingKey { case `default`, allowUserSites, list }
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.default = try? c.decodeIfPresent(String.self, forKey: .default)
        allowUserSites = (try? c.decodeIfPresent(Bool.self, forKey: .allowUserSites)) ?? allowUserSites
        // One broken entry must not drop the others.
        if var entries = try? c.nestedUnkeyedContainer(forKey: .list) {
            var result: [AppConfig.SiteEntry] = []
            while !entries.isAtEnd {
                if let entry = try? entries.decode(AppConfig.SiteEntry.self) {
                    result.append(entry)
                } else if (try? entries.decode(DiscardedValue.self)) == nil {
                    break
                }
            }
            list = result
        }
    }
}

extension AppConfig.Modes {
    private enum CodingKeys: String, CodingKey { case reader, editor, admin }
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reader = (try? c.decodeIfPresent(Bool.self, forKey: .reader)) ?? reader
        editor = (try? c.decodeIfPresent(Bool.self, forKey: .editor)) ?? editor
        admin = (try? c.decodeIfPresent(Bool.self, forKey: .admin)) ?? admin
    }
}

extension AppConfig.Features {
    private enum CodingKeys: String, CodingKey { case offline, bookmarks, share, requireAltText }
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        offline = (try? c.decodeIfPresent(Bool.self, forKey: .offline)) ?? offline
        bookmarks = (try? c.decodeIfPresent(Bool.self, forKey: .bookmarks)) ?? bookmarks
        share = (try? c.decodeIfPresent(Bool.self, forKey: .share)) ?? share
        requireAltText = (try? c.decodeIfPresent(Bool.self, forKey: .requireAltText)) ?? requireAltText
    }
}

extension AppConfig.Media {
    private enum CodingKeys: String, CodingKey { case defaultParentLocationId, imageAlias, thumbnailAlias }
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultParentLocationId = try? c.decodeIfPresent(Int.self, forKey: .defaultParentLocationId)
        imageAlias = (try? c.decodeIfPresent(String.self, forKey: .imageAlias)) ?? imageAlias
        thumbnailAlias = (try? c.decodeIfPresent(String.self, forKey: .thumbnailAlias)) ?? thumbnailAlias
    }
}

/// Skips one value of any shape in an unkeyed container.
private struct DiscardedValue: Decodable {
    init(from decoder: Decoder) throws {}
}

/// A #RRGGBB colour, parsed and checked for contrast (spec section 11).
public struct HexColor: Hashable, Sendable {
    public let red: Double, green: Double, blue: Double

    public init?(_ text: String) {
        var hex = text.trimmingCharacters(in: .whitespaces)
        guard hex.hasPrefix("#") else { return nil }
        hex.removeFirst()
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        red = Double((value >> 16) & 0xFF) / 255
        green = Double((value >> 8) & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
    }

    public init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }

    /// WCAG 2 relative luminance.
    public var luminance: Double {
        func channel(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    public func contrast(with other: HexColor) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Mixes with black (on a light background) or white (on a dark one) in small steps until the contrast against
    /// `background` reaches `ratio`. Spec section 11: a white-label colour that is too weak is shifted, never used as is.
    public func adjusted(toContrast ratio: Double, against background: HexColor) -> HexColor {
        if contrast(with: background) >= ratio { return self }
        let target: Double = background.luminance > 0.5 ? 0 : 1
        var color = self
        for step in 1...40 {
            let t = Double(step) / 40
            color = HexColor(red: red + (target - red) * t, green: green + (target - green) * t, blue: blue + (target - blue) * t)
            if color.contrast(with: background) >= ratio { return color }
        }
        return color
    }

    public static let white = HexColor(red: 1, green: 1, blue: 1)
    public static let darkBackground = HexColor("#0E1116")!
}
