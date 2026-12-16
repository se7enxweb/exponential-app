// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import ExponentialClient

/// Reads recorded answers of the content API from a directory, for UI tests, screenshots and SwiftUI previews
/// (spec section 19: "never a live server in CI"). The app only uses it in debug builds started by a UI test;
/// release builds carry no fixtures.
///
/// Files: version.json, resolve_root.json, location_<id>.json, children_<id>.json, search.json, classes.json,
/// class_<identifier>.json. A missing file answers notFound, as the server would.
public final class FixtureContentReader: ContentReading, @unchecked Sendable {
    private let directory: URL
    private let decoder = ExponentialClientAPIConfiguration().codableHelper.jsonDecoder
    private var pinned: Set<Int> = []
    private let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
    }

    private func load<T: Decodable & Sendable>(_ name: String, as type: T.Type = T.self) throws -> Fetched<T> {
        let url = directory.appendingPathComponent(name + ".json")
        guard let data = try? Data(contentsOf: url) else { throw AppError.notFound }
        do {
            return Fetched(value: try decoder.decode(T.self, from: data), origin: .network, fetchedAt: Date(), body: data)
        } catch {
            throw AppError.invalidResponse
        }
    }

    public func version() async throws -> APIVersion { try load("version", as: APIVersion.self).value }
    public func location(_ id: Int) async throws -> Fetched<ContentItem> { try load("location_\(id)") }

    public func content(_ id: Int) async throws -> Fetched<ContentItem> {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for file in files where file.hasPrefix("location_") {
            let name = String(file.dropLast(5))
            if let item: Fetched<ContentItem> = try? load(name), item.value.id == id { return item }
        }
        throw AppError.notFound
    }

    public func resolve(path: String) async throws -> Fetched<ContentItem> {
        path == "/" || path.isEmpty ? try load("resolve_root") : try load("resolve_" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).replacingOccurrences(of: "/", with: "_"))
    }

    public func children(of locationID: Int, offset: Int, limit: Int, sort: ChildSort?, order: ChildOrder?) async throws -> Fetched<ContentPage> {
        guard offset == 0 else {
            let empty = try load("children_\(locationID)", as: ContentPage.self)
            var page = empty.value
            page.items = []
            page.offset = offset
            page.nextCursor = nil
            return Fetched(value: page, origin: .network, fetchedAt: Date())
        }
        return try load("children_\(locationID)")
    }

    public func search(_ query: String, classIdentifier: String?, offset: Int, limit: Int) async throws -> Fetched<ContentPage> {
        try load("search")
    }

    public func classes() async throws -> Fetched<ContentClassList> { try load("classes") }
    public func contentClass(_ identifier: String) async throws -> Fetched<ContentClass> { try load("class_\(identifier)") }

    public func setPinned(_ isPinned: Bool, location id: Int, title: String) async {
        updatePinned(isPinned, id)
    }

    public func isPinned(location id: Int) async -> Bool {
        readPinned(id)
    }

    private func updatePinned(_ isPinned: Bool, _ id: Int) {
        lock.lock(); defer { lock.unlock() }
        if isPinned { pinned.insert(id) } else { pinned.remove(id) }
    }

    private func readPinned(_ id: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return pinned.contains(id)
    }
}
