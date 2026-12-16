// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// The routes of spec 3.3, the same on every platform. On Apple platforms they arrive as `{scheme}:/browse/97`
/// (or `{scheme}://browse/97`, which some apps produce) through onOpenURL.
public enum Route: Hashable, Sendable {
    case home
    case site(String)
    case browse(locationID: Int)
    case content(contentID: Int)
    case location(locationID: Int)
    case path(String)
    case search(query: String, classes: [String])
    case saved
    case drafts
    case newContent(parentLocationID: Int?, classIdentifier: String?)
    case edit(contentID: Int, version: Int?, language: String?)
    case versions(contentID: Int)
    case admin(AdminScreen?)
    case settings
    case oauthCallback

    public enum AdminScreen: String, Hashable, Sendable, CaseIterable {
        case approvals, notifications, users, cache, system
    }

    public var mode: AppMode? {
        switch self {
        case .drafts, .newContent, .edit, .versions: return .editor
        case .admin: return .admin
        case .home, .browse, .content, .location, .path, .search, .saved: return .reader
        case .site, .settings, .oauthCallback: return nil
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
        case "browse": return int(0).map { .browse(locationID: $0) }
        case "content": return int(0).map { .content(contentID: $0) }
        case "location": return int(0).map { .location(locationID: $0) }
        case "path": return .path("/" + rest.joined(separator: "/"))
        case "search":
            let classes = (query["classes"] ?? "").split(separator: ",").map(String.init).filter { !$0.isEmpty }
            return .search(query: query["q"] ?? "", classes: classes)
        case "saved": return .saved
        case "settings": return .settings
        case "oauth": return rest.first == "callback" ? .oauthCallback : nil
        case "admin":
            guard let screen = rest.first else { return .admin(nil) }
            return AdminScreen(rawValue: screen).map { .admin($0) }
        case "edit":
            guard let second = rest.first else { return nil }
            if second == "drafts" { return .drafts }
            if second == "new" { return .newContent(parentLocationID: query["parent"].flatMap(Int.init), classIdentifier: query["class"]) }
            guard let id = Int(second) else { return nil }
            if rest.count > 1, rest[1] == "versions" { return .versions(contentID: id) }
            return .edit(contentID: id, version: int(1), language: query["language"])
        default:
            return nil
        }
    }

    /// The path form (for state restoration and sharing between devices of the same person).
    public var path: String {
        switch self {
        case .home: return "/"
        case .site(let id): return "/s/\(id)"
        case .browse(let id): return "/browse/\(id)"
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
        case .newContent(let parent, let cls):
            var c = URLComponents()
            c.path = "/edit/new"
            c.queryItems = [parent.map { URLQueryItem(name: "parent", value: String($0)) }, cls.map { URLQueryItem(name: "class", value: $0) }].compactMap { $0 }
            return c.string ?? "/edit/new"
        case .edit(let id, let version, let language):
            var p = "/edit/\(id)"
            if let version { p += "/\(version)" }
            if let language { p += "?language=\(language)" }
            return p
        case .versions(let id): return "/edit/\(id)/versions"
        case .admin(let screen): return "/admin" + (screen.map { "/\($0.rawValue)" } ?? "")
        case .settings: return "/settings"
        case .oauthCallback: return "/oauth/callback"
        }
    }
}
