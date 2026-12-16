// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// One Exponential installation the app talks to (spec 5.3 `Site`, section 7).
///
/// `baseURL` is the address of the site as a visitor types it (https://www.example.com, or with a siteaccess path
/// such as https://www.example.com/site). The API and token paths are below the host root, as the kernel serves
/// them; `oauth/authorize` is a module view and so is reached through the siteaccess of `baseURL`.
public struct SiteDescriptor: Codable, Hashable, Identifiable, Sendable {
    public static let defaultClientID = "exponential-app"

    /// A slug: [a-z0-9][a-z0-9_-]*
    public var id: String
    public var name: String
    public var baseURL: URL
    /// Sent as X-Siteaccess when set (spec 5.1).
    public var siteaccess: String?
    public var clientID: String?
    /// The site came from the white-label configuration: it cannot be removed when the list is locked.
    public var isPreset: Bool
    /// The root location, learned from the GraphQL siteaccess answer; 2 is the content root of every installation.
    public var rootLocationID: Int
    /// A personal API key (expk_...) is used instead of OAuth (spec section 6, advanced). The key itself is in the
    /// Keychain, like a token; this flag only says which kind of credential the site has.
    public var usesAPIKey: Bool

    public init(
        id: String,
        name: String,
        baseURL: URL,
        siteaccess: String? = nil,
        clientID: String? = SiteDescriptor.defaultClientID,
        isPreset: Bool = false,
        rootLocationID: Int = 2,
        usesAPIKey: Bool = false
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.siteaccess = siteaccess
        self.clientID = clientID
        self.isPreset = isPreset
        self.rootLocationID = rootLocationID
        self.usesAPIKey = usesAPIKey
    }

    public static let apiPath = "/api/content/v1"
    public static let graphQLPath = "/api/graphql"
    public static let tokenPath = "/api/auth/v1/oauth/token"
    public static let authorizePath = "/oauth/authorize"

    /// scheme://host[:port], without the siteaccess path.
    public var origin: URL {
        var components = URLComponents()
        components.scheme = baseURL.scheme
        components.host = baseURL.host
        components.port = baseURL.port
        return components.url ?? baseURL
    }

    private var originString: String { origin.absoluteString.trimmingTrailingSlashes() }

    /// The base path the generated client puts in front of every operation.
    public var apiBasePath: String { originString + Self.apiPath }
    public var graphQLURL: URL { URL(string: originString + Self.graphQLPath)! }
    public var tokenURL: URL { URL(string: originString + Self.tokenPath)! }
    public var authorizeURL: URL { URL(string: baseURL.absoluteString.trimmingTrailingSlashes() + Self.authorizePath)! }

    /// A feature-set operation below the content API: `/api/content/v1/<set>/<path>`.
    public func operationURL(_ path: String) -> URL {
        URL(string: apiBasePath + "/" + path.trimmingSlashes())!
    }

    /// An address on the site itself, for "Open in browser" and sharing. Absolute URLs pass through.
    public func webURL(for pathOrURL: String) -> URL? {
        if let url = URL(string: pathOrURL), url.scheme != nil { return url }
        return URL(string: baseURL.absoluteString.trimmingTrailingSlashes() + "/" + pathOrURL.trimmingSlashes())
    }

    /// True when a link points into this site (rich text links open in the app, spec section 10).
    public func isSameSite(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return url.scheme == nil }
        return host == baseURL.host?.lowercased()
    }

    /// Normalises what a person typed into a site address: adds https, drops a query and a trailing slash.
    /// Returns nil when it is not a usable address. Plain http only in debug builds (spec section 7).
    public static func normalizedBaseURL(from input: String, allowHTTP: Bool = false) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        let lower = text.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            text = "https://" + text
        }
        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || (allowHTTP && scheme == "http"),
              let host = components.host, !host.isEmpty, host.contains(".") || host == "localhost"
        else { return nil }
        components.scheme = scheme
        components.host = host.lowercased()
        components.query = nil
        components.fragment = nil
        components.user = nil
        components.password = nil
        components.path = components.path.trimmingTrailingSlashes()
        return components.url
    }

    /// A slug id for a site a person added: the host and path, lowercased, other characters as "-".
    public static func slug(for url: URL) -> String {
        let raw = ((url.host ?? "site") + url.path).lowercased()
        var slug = ""
        for scalar in raw.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "_" {
                slug.unicodeScalars.append(scalar)
            } else if !slug.hasSuffix("-") {
                slug.append("-")
            }
        }
        while slug.hasPrefix("-") || slug.hasPrefix("_") { slug.removeFirst() }
        while slug.hasSuffix("-") { slug.removeLast() }
        return slug.isEmpty ? "site" : slug
    }
}

extension String {
    func trimmingTrailingSlashes() -> String {
        var s = self
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    func trimmingSlashes() -> String {
        var s = trimmingTrailingSlashes()
        while s.hasPrefix("/") { s.removeFirst() }
        return s
    }
}
