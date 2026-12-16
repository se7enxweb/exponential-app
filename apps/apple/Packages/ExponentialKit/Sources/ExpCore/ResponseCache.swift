// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// The HTTP-level offline cache of one site (spec section 8): response bodies with their ETag, least recently used
/// eviction of unpinned entries above a byte limit, pinned entries kept until unpinned.
///
/// Keys are `method path?query|user`, so a signed-in answer is never served to the anonymous user and the other way
/// round. Bodies are files in the directory; an index file holds the metadata.
public actor ResponseCache {
    public struct Entry: Codable, Sendable, Equatable {
        public var key: String
        public var etag: String?
        public var fetchedAt: Date
        public var lastAccess: Date
        public var bytes: Int
        public var pinned: Bool
        /// Fetched with a token: removed at sign-out (spec section 8, last point).
        public var isPrivate: Bool
        /// A display name for the offline list (R5).
        public var title: String?
    }

    public struct Stored: Sendable {
        public let data: Data
        public let entry: Entry
    }

    private let directory: URL?
    private var index: [String: Entry] = [:]
    private var memory: [String: Data] = [:]
    public private(set) var limitBytes: Int
    private let now: @Sendable () -> Date

    /// `directory` nil: memory only (tests, previews).
    public init(directory: URL?, limitBytes: Int = 200 * 1024 * 1024, now: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory
        self.limitBytes = limitBytes
        self.now = now
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if let data = try? Data(contentsOf: directory.appendingPathComponent("index.json")),
               let saved = try? JSONDecoder().decode([String: Entry].self, from: data) {
                index = saved
            }
        }
    }

    public static func key(method: String = "GET", url: String, userID: String?) -> String {
        "\(method.uppercased()) \(url)|\(userID ?? "anonymous")"
    }

    public func setLimit(_ bytes: Int) {
        limitBytes = bytes
        evict()
    }

    public func lookup(_ key: String) -> Stored? {
        guard var entry = index[key], let data = body(for: key) else { return nil }
        entry.lastAccess = now()
        index[key] = entry
        return Stored(data: data, entry: entry)
    }

    public func etag(for key: String) -> String? {
        index[key]?.etag
    }

    public func store(_ data: Data, for key: String, etag: String?, isPrivate: Bool, title: String? = nil) {
        let pinned = index[key]?.pinned ?? false
        let entry = Entry(key: key, etag: etag, fetchedAt: now(), lastAccess: now(), bytes: data.count,
                          pinned: pinned, isPrivate: isPrivate, title: title ?? index[key]?.title)
        index[key] = entry
        writeBody(data, for: key)
        evict()
        saveIndex()
    }

    /// A 304 answer: the stored body is current again.
    public func touch(_ key: String) {
        guard var entry = index[key] else { return }
        entry.fetchedAt = now()
        entry.lastAccess = now()
        index[key] = entry
        saveIndex()
    }

    public func setPinned(_ pinned: Bool, for key: String, title: String? = nil) {
        guard var entry = index[key] else { return }
        entry.pinned = pinned
        if let title { entry.title = title }
        index[key] = entry
        if !pinned { evict() }
        saveIndex()
    }

    public func isPinned(_ key: String) -> Bool {
        index[key]?.pinned ?? false
    }

    public var pinnedEntries: [Entry] {
        index.values.filter(\.pinned).sorted { $0.fetchedAt > $1.fetchedAt }
    }

    public var totalBytes: Int {
        index.values.reduce(0) { $0 + $1.bytes }
    }

    public var allKeys: [String] { Array(index.keys) }

    /// Sign-out: everything fetched with a token goes.
    public func removePrivate() {
        for (key, entry) in index where entry.isPrivate { remove(key) }
        saveIndex()
    }

    public func removeAll(keepPinned: Bool = false) {
        for (key, entry) in index where !(keepPinned && entry.pinned) { remove(key) }
        saveIndex()
    }

    // MARK: - Internals

    private func remove(_ key: String) {
        index[key] = nil
        memory[key] = nil
        if let url = fileURL(for: key) { try? FileManager.default.removeItem(at: url) }
    }

    private func evict() {
        var total = totalBytes
        guard total > limitBytes else { return }
        for entry in index.values.filter({ !$0.pinned }).sorted(by: { $0.lastAccess < $1.lastAccess }) {
            remove(entry.key)
            total -= entry.bytes
            if total <= limitBytes { break }
        }
    }

    private func fileURL(for key: String) -> URL? {
        directory?.appendingPathComponent(Self.fileName(for: key))
    }

    static func fileName(for key: String) -> String {
        SHA256Digest.hash(Data(key.utf8)).map { String(format: "%02x", $0) }.joined() + ".body"
    }

    private func body(for key: String) -> Data? {
        if let data = memory[key] { return data }
        guard let url = fileURL(for: key) else { return nil }
        return try? Data(contentsOf: url)
    }

    private func writeBody(_ data: Data, for key: String) {
        if let url = fileURL(for: key) {
            try? data.write(to: url, options: [.atomic])
        } else {
            memory[key] = data
        }
    }

    private func saveIndex() {
        guard let directory, let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: directory.appendingPathComponent("index.json"), options: [.atomic])
    }
}
