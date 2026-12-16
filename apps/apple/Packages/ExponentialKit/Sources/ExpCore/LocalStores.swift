// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// A Codable value in one JSON file (Application Support), written atomically. Nil URL: memory only.
public final class JSONFileStore<Value: Codable & Sendable>: @unchecked Sendable {
    private let url: URL?
    private let lock = NSLock()
    private var cached: Value?

    public init(url: URL?) {
        self.url = url
        if let url {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
    }

    public func load() -> Value? {
        lock.lock(); defer { lock.unlock() }
        if let cached { return cached }
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        cached = try? JSONDecoder().decode(Value.self, from: data)
        return cached
    }

    public func save(_ value: Value) {
        lock.lock(); defer { lock.unlock() }
        cached = value
        guard let url, let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: [.atomic])
    }
}

/// Spec 5.3 `Bookmark`. Local always; merged with server bookmarks when the set is on (later wave).
public struct Bookmark: Codable, Hashable, Identifiable, Sendable {
    public var siteID: String
    public var contentID: Int
    public var locationID: Int
    public var name: String
    public var classIdentifier: String?
    public var addedAt: Date
    public var serverID: Int?

    public var id: String { "\(siteID)/\(locationID)" }

    public init(siteID: String, contentID: Int, locationID: Int, name: String, classIdentifier: String?, addedAt: Date = Date(), serverID: Int? = nil) {
        self.siteID = siteID
        self.contentID = contentID
        self.locationID = locationID
        self.name = name
        self.classIdentifier = classIdentifier
        self.addedAt = addedAt
        self.serverID = serverID
    }
}

/// The persisted state of the app that is not secret and not cache: sites, the current site, bookmarks, recent
/// searches, the last mode per site.
public struct AppState: Codable, Sendable, Equatable {
    public var sites: [SiteDescriptor] = []
    public var currentSiteID: String?
    public var bookmarks: [Bookmark] = []
    /// Per site, newest first, at most 20 (spec R4).
    public var recentSearches: [String: [String]] = [:]
    public var lastMode: [String: AppMode] = [:]
    public var appearance: Appearance = .system
    public var offlineLimitMB: Int = 200

    public enum Appearance: String, Codable, Sendable, CaseIterable {
        case system, light, dark
    }

    public init() {}

    public static let maxRecentSearches = 20

    public mutating func addRecentSearch(_ query: String, site: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return }
        var list = recentSearches[site] ?? []
        list.removeAll { $0.caseInsensitiveCompare(q) == .orderedSame }
        list.insert(q, at: 0)
        recentSearches[site] = Array(list.prefix(Self.maxRecentSearches))
    }

    public func isBookmarked(site: String, location: Int) -> Bool {
        bookmarks.contains { $0.siteID == site && $0.locationID == location }
    }

    public mutating func toggleBookmark(_ bookmark: Bookmark) {
        if let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) {
            bookmarks.remove(at: index)
        } else {
            bookmarks.insert(bookmark, at: 0)
        }
    }

    /// Merges the preset sites of the configuration: new presets are added, changed presets updated, presets no
    /// longer in the configuration removed. Sites the person added stay unless the list is locked.
    public mutating func mergePresets(_ presets: [SiteDescriptor], allowUserSites: Bool, defaultSiteID: String?) {
        var merged: [SiteDescriptor] = []
        for preset in presets {
            if var existing = sites.first(where: { $0.id == preset.id }) {
                existing.name = preset.name
                existing.baseURL = preset.baseURL
                existing.siteaccess = preset.siteaccess
                existing.clientID = preset.clientID
                existing.isPreset = true
                merged.append(existing)
            } else {
                merged.append(preset)
            }
        }
        if allowUserSites {
            merged += sites.filter { site in !site.isPreset && !merged.contains { $0.id == site.id } }
        }
        sites = merged
        if currentSiteID == nil || !sites.contains(where: { $0.id == currentSiteID }) {
            currentSiteID = defaultSiteID.flatMap { id in sites.first { $0.id == id }?.id } ?? sites.first?.id
        }
    }

    /// A unique id for a site a person adds.
    public func uniqueSiteID(for url: URL) -> String {
        let base = SiteDescriptor.slug(for: url)
        var candidate = base
        var n = 2
        while sites.contains(where: { $0.id == candidate }) {
            candidate = "\(base)-\(n)"
            n += 1
        }
        return candidate
    }
}
