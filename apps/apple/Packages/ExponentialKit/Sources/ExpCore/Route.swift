// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// The routes of spec 3.3, the same on every platform. On Apple platforms they arrive as `{scheme}:/browse/97`
/// (or `{scheme}://browse/97`, which some apps produce) through onOpenURL.
public enum Route: Hashable, Sendable {
    case home
    case site(String)
    /// R2; nil: the site's root location.
    case browse(locationID: Int?)
    case content(contentID: Int)
    case location(locationID: Int)
    case path(String)
    case search(query: String, classes: [String])
    case saved
    case drafts
    case newContent(parentLocationID: Int?, classIdentifier: String?)
    /// E4
    case media
    /// E3 on a version (a draft).
    case edit(contentID: Int, version: Int, language: String?)
    /// E3 starting from the published version.
    case editCurrent(contentID: Int, language: String?)
    /// E5, E6, E7 as tabs of one object screen.
    case object(contentID: Int, tab: ObjectTab)
    case admin(AdminScreen?)
    case settings
    case signIn
    case about
    /// Checks a site and offers to add it (the link of Setup > App Connect).
    case addSite(url: String?)
    case oauthCallback

    public enum AdminScreen: String, Hashable, Sendable, CaseIterable {
        case approvals, notifications, users, cache, system
    }

    public enum ObjectTab: String, Hashable, Sendable, CaseIterable, Identifiable {
        case locations, translations, versions
        public var id: String { rawValue }
    }

    public var mode: AppMode? {
        switch self {
        case .drafts, .newContent, .media, .edit, .editCurrent, .object: return .editor
        case .admin: return .admin
        case .home, .browse, .content, .location, .path, .search, .saved: return .reader
        case .site, .settings, .signIn, .about, .addSite, .oauthCallback: return nil
        }
    }

    /// Parses a deep link of the configured scheme; nil for anything else.
    public static func parse(_ url: URL, scheme: String) -> Route? {
        parse(url, schemes: [scheme])
    }

    /// Parses a deep link of any of the schemes (the native app's own, and the shared one of the sign-in redirect).
    public static func parse(_ url: URL, schemes: [String]) -> Route? {
        guard let s = url.scheme?.lowercased(), schemes.contains(where: { $0.lowercased() == s }) else { return nil }
        var segments: [String] = []
        if let host = url.host, !host.isEmpty { segments.append(host) }
        segments += url.path.split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }
        let query = Dictionary(
            (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { first, _ in first })
        return parse(segments: segments, query: query)
    }

    static func parse(segments: [String], query: [String: String]) -> Route? {
        guard let first = segments.first else { return .home }
        let rest = Array(segments.dropFirst())
        func int(_ i: Int) -> Int? { rest.count > i ? Int(rest[i]) : nil }
        switch first {
        case "s": return rest.first.map { .site($0) }
        case "browse":
            if rest.isEmpty { return .browse(locationID: nil) }
            return int(0).map { .browse(locationID: $0) }
        case "content": return int(0).map { .content(contentID: $0) }
        case "location": return int(0).map { .location(locationID: $0) }
        case "path": return .path("/" + rest.joined(separator: "/"))
        case "search":
            let classes = (query["classes"] ?? "").split(separator: ",").map(String.init).filter { !$0.isEmpty }
            return .search(query: query["q"] ?? "", classes: classes)
        case "saved": return .saved
        case "settings": return .settings
        case "signin": return .signIn
        case "about": return .about
        case "add-site":
            let url = query["url"].flatMap { $0.isEmpty ? nil : $0 }
            return .addSite(url: url)
        case "oauth": return rest.first == "callback" ? .oauthCallback : nil
        case "admin":
            guard let screen = rest.first else { return .admin(nil) }
            return AdminScreen(rawValue: screen).map { .admin($0) }
        case "edit":
            guard let second = rest.first else { return nil }
            if second == "drafts" { return .drafts }
            if second == "media" { return .media }
            if second == "new" { return .newContent(parentLocationID: query["parent"].flatMap(Int.init), classIdentifier: query["class"]) }
            guard let id = Int(second), rest.count == 2 else { return nil }
            let language = query["language"].flatMap { $0.isEmpty ? nil : $0 }
            if rest[1] == "current" { return .editCurrent(contentID: id, language: language) }
            if let tab = ObjectTab(rawValue: rest[1]) { return .object(contentID: id, tab: tab) }
            return Int(rest[1]).map { .edit(contentID: id, version: $0, language: language) }
        default:
            return nil
        }
    }

    /// The path form (for state restoration and sharing between devices of the same person).
    public var path: String {
        func withLanguage(_ p: String, _ language: String?) -> String {
            guard let language else { return p }
            var c = URLComponents()
            c.path = p
            c.queryItems = [URLQueryItem(name: "language", value: language)]
            return c.string ?? p
        }
        switch self {
        case .home: return "/"
        case .site(let id): return "/s/\(id)"
        case .browse(let id): return "/browse" + (id.map { "/\($0)" } ?? "")
        case .content(let id): return "/content/\(id)"
        case .location(let id): return "/location/\(id)"
        case .path(let p): return "/path" + (p.hasPrefix("/") ? p : "/" + p)
        case .search(let q, let classes):
            var c = URLComponents()
            c.path = "/search"
            c.queryItems = [URLQueryItem(name: "q", value: q)] + (classes.isEmpty ? [] : [URLQueryItem(name: "classes", value: classes.joined(separator: ","))])
            return c.string ?? "/search"
        case .saved: return "/saved"
        case .drafts: return "/edit/drafts"
        case .media: return "/edit/media"
        case .newContent(let parent, let cls):
            var c = URLComponents()
            c.path = "/edit/new"
            c.queryItems = [parent.map { URLQueryItem(name: "parent", value: String($0)) }, cls.map { URLQueryItem(name: "class", value: $0) }].compactMap { $0 }
            return c.string ?? "/edit/new"
        case .edit(let id, let version, let language): return withLanguage("/edit/\(id)/\(version)", language)
        case .editCurrent(let id, let language): return withLanguage("/edit/\(id)/current", language)
        case .object(let id, let tab): return "/edit/\(id)/\(tab.rawValue)"
        case .admin(let screen): return "/admin" + (screen.map { "/\($0.rawValue)" } ?? "")
        case .settings: return "/settings"
        case .signIn: return "/signin"
        case .about: return "/about"
        case .addSite(let url):
            guard let url else { return "/add-site" }
            var c = URLComponents()
            c.path = "/add-site"
            c.queryItems = [URLQueryItem(name: "url", value: url)]
            return c.string ?? "/add-site"
        case .oauthCallback: return "/oauth/callback"
        }
    }
}
