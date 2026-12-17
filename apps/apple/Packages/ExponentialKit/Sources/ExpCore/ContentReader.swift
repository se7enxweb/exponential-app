// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ExponentialClient

public typealias ContentItem = ExponentialClient.Content
/// JSON as the client reads it, for the layers that do not import the client.
public typealias APIJSON = ExponentialClient.JSONValue
/// A draft of the requester on the site (editorial.myDrafts), for the layers that do not import the client.
public typealias ServerDraft = ExponentialClient.EditorialMyDraft
public typealias ContentLocation = ExponentialClient.Location
public typealias ContentClassField = ExponentialClient.ContentClassField
public typealias ContentPage = ExponentialClient.ContentPage
public typealias ContentClass = ExponentialClient.ContentClass
public typealias ContentClassList = ExponentialClient.ContentClassList
public typealias APIVersion = ExponentialClient.Version
public typealias ChildSort = ContentAPI.Sort_listChildren
public typealias ChildOrder = ContentAPI.Order_listChildren

/// An answer, and where it came from (spec section 8: stale-while-revalidate, the "Updated ..." stamp and the
/// offline banner need to know).
/// Where an answer came from.
public enum FetchOrigin: Sendable, Equatable {
    /// A fresh 200.
    case network
    /// 304: the stored body is still current.
    case revalidated
    /// The site could not be reached; this is what was saved.
    case offline
}

public struct Fetched<Value: Sendable>: Sendable {
    public typealias Origin = FetchOrigin

    public let value: Value
    public let origin: Origin
    /// When the server last confirmed this answer.
    public let fetchedAt: Date
    /// The raw JSON, for the order of the fields (Swift dictionaries do not keep it).
    public let body: Data?

    public init(value: Value, origin: Origin, fetchedAt: Date, body: Data? = nil) {
        self.value = value
        self.origin = origin
        self.fetchedAt = fetchedAt
        self.body = body
    }

    public func map<T: Sendable>(_ transform: (Value) -> T) -> Fetched<T> {
        Fetched<T>(value: transform(value), origin: origin, fetchedAt: fetchedAt, body: body)
    }
}

/// The reads of Reader mode, all from the core content contract (spec 5.2, R1 to R4).
public protocol ContentReading: Sendable {
    func version() async throws -> APIVersion
    func location(_ id: Int) async throws -> Fetched<ContentItem>
    func content(_ id: Int) async throws -> Fetched<ContentItem>
    func resolve(path: String) async throws -> Fetched<ContentItem>
    func children(of locationID: Int, offset: Int, limit: Int, sort: ChildSort?, order: ChildOrder?) async throws -> Fetched<ContentPage>
    func search(_ query: String, classIdentifier: String?, offset: Int, limit: Int) async throws -> Fetched<ContentPage>
    func classes() async throws -> Fetched<ContentClassList>
    func contentClass(_ identifier: String) async throws -> Fetched<ContentClass>
    /// Saved offline (spec section 8, "Save offline").
    func setPinned(_ pinned: Bool, location id: Int, title: String) async
    func isPinned(location id: Int) async -> Bool
}

/// ContentReading against a live site with the generated client, the offline cache and the session.
public final class LiveContentReader: ContentReading, @unchecked Sendable {
    public let site: SiteDescriptor
    private let session: SessionManager
    private let cache: ResponseCache
    private let language: String?
    private let imageAliases: String?
    private let now: @Sendable () -> Date

    private let api: APIContext

    public init(site: SiteDescriptor, session: SessionManager, cache: ResponseCache, language: String? = nil,
                imageAliases: [String] = [], transport: HTTPTransport? = nil, now: @escaping @Sendable () -> Date = { Date() }) {
        self.site = site
        self.session = session
        self.cache = cache
        self.api = APIContext(site: site, session: session, transport: transport ?? session.httpTransport)
        self.language = language
        self.imageAliases = imageAliases.isEmpty ? nil : imageAliases.joined(separator: ",")
        self.now = now
    }

    private func configuration(bearer: String?) -> ExponentialClientAPIConfiguration {
        api.configuration(bearer: bearer)
    }

    public func version() async throws -> APIVersion {
        try await fetch(title: nil) { ContractAPI.getVersionWithRequestBuilder(apiConfiguration: $0) }.value
    }

    public func location(_ id: Int) async throws -> Fetched<ContentItem> {
        try await fetch(title: nil) { [language, imageAliases] in
            ContentAPI.getLocationWithRequestBuilder(locationId: id, lang: language, imageAliases: imageAliases, apiConfiguration: $0)
        }
    }

    public func content(_ id: Int) async throws -> Fetched<ContentItem> {
        try await fetch(title: nil) { [language, imageAliases] in
            ContentAPI.getContentWithRequestBuilder(contentId: id, lang: language, imageAliases: imageAliases, apiConfiguration: $0)
        }
    }

    public func resolve(path: String) async throws -> Fetched<ContentItem> {
        try await fetch(title: nil) { [language, imageAliases] in
            // urlAlias is the parameter since 6.0.15; older kernels know only path and refuse urlAlias alone, so both go
            ContentAPI.resolvePathWithRequestBuilder(urlAlias: path, path: path, lang: language, imageAliases: imageAliases, apiConfiguration: $0)
        }
    }

    public func children(of locationID: Int, offset: Int, limit: Int, sort: ChildSort?, order: ChildOrder?) async throws -> Fetched<ContentPage> {
        try await fetch(title: nil) { [language, imageAliases] in
            ContentAPI.listChildrenWithRequestBuilder(locationId: locationID, lang: language, imageAliases: imageAliases,
                                                      limit: limit, offset: offset, sort: sort, order: order, apiConfiguration: $0)
        }
    }

    public func search(_ query: String, classIdentifier: String?, offset: Int, limit: Int) async throws -> Fetched<ContentPage> {
        try await fetch(title: nil) { [language, imageAliases] in
            ContentAPI.searchWithRequestBuilder(q: query, _class: classIdentifier, lang: language, imageAliases: imageAliases,
                                                limit: limit, offset: offset, apiConfiguration: $0)
        }
    }

    public func classes() async throws -> Fetched<ContentClassList> {
        try await fetch(title: nil) { ClassesAPI.listClassesWithRequestBuilder(apiConfiguration: $0) }
    }

    public func contentClass(_ identifier: String) async throws -> Fetched<ContentClass> {
        try await fetch(title: nil) { ClassesAPI.getClassWithRequestBuilder(identifier: identifier, apiConfiguration: $0) }
    }

    private func locationKey(_ id: Int) async -> String {
        let bearer = await session.bearer(for: site)
        let builder = ContentAPI.getLocationWithRequestBuilder(locationId: id, lang: language, imageAliases: imageAliases,
                                                               apiConfiguration: configuration(bearer: bearer))
        return ResponseCache.key(url: builder.URLString, userID: bearer == nil ? nil : "signed-in")
    }

    public func setPinned(_ pinned: Bool, location id: Int, title: String) async {
        await cache.setPinned(pinned, for: await locationKey(id), title: title)
    }

    public func isPinned(location id: Int) async -> Bool {
        await cache.isPinned(await locationKey(id))
    }

    /// One read with the cache policy of spec section 8:
    /// send If-None-Match with the stored ETag; 304 reuses the stored body; no connection serves the stored body as
    /// offline; a 401 with a token refreshes once and repeats the request.
    func fetch<T: Decodable & Sendable>(
        title: String?,
        retried: Bool = false,
        _ make: (ExponentialClientAPIConfiguration) -> RequestBuilder<T>
    ) async throws -> Fetched<T> {
        let bearer = await session.bearer(for: site, forceRefresh: retried)
        let configuration = configuration(bearer: bearer)
        let builder = make(configuration)
        let key = ResponseCache.key(url: builder.URLString, userID: bearer == nil ? nil : "signed-in")
        if let etag = await cache.etag(for: key) {
            _ = builder.addHeader(name: "If-None-Match", value: etag)
        }
        do {
            let response = try await builder.execute()
            if let data = response.bodyData {
                await cache.store(data, for: key, etag: response.header.value(forHeader: "ETag"), isPrivate: bearer != nil, title: title)
            }
            return Fetched(value: response.body, origin: .network, fetchedAt: now(), body: response.bodyData)
        } catch {
            if case let ErrorResponse.error(status, _, _, _) = error {
                if status == 304, let stored = await cache.lookup(key),
                   let value = try? configuration.codableHelper.jsonDecoder.decode(T.self, from: stored.data) {
                    await cache.touch(key)
                    return Fetched(value: value, origin: .revalidated, fetchedAt: now(), body: stored.data)
                }
                if status == 401, bearer != nil, !retried {
                    return try await fetch(title: title, retried: true, make)
                }
            }
            let mapped = AppError.from(error)
            if mapped == .offline, let stored = await cache.lookup(key),
               let value = try? configuration.codableHelper.jsonDecoder.decode(T.self, from: stored.data) {
                return Fetched(value: value, origin: .offline, fetchedAt: stored.entry.fetchedAt, body: stored.data)
            }
            throw mapped
        }
    }
}

/// Convenience over the 0.0.3 model, where location, dates and fields are optional or generic JSON.
public extension ContentItem {
    /// The location this answer was read at, else the main location.
    var locationID: Int { location?.id ?? mainLocationId ?? 0 }
    var isHidden: Bool { location?.hidden ?? false }
    var isInvisible: Bool { location?.invisible ?? false }
    var locationPath: String { location?.pathString ?? "" }
    var fieldMap: [String: APIJSON] { fields.dictionaryValue ?? [:] }
    var publishedDate: Date { published ?? modified ?? Date(timeIntervalSince1970: 0) }
    var modifiedDate: Date { modified ?? published ?? Date(timeIntervalSince1970: 0) }
    /// The address on the site (absolute URL alias), for sharing and the browser.
    var webPath: String { url ?? location?.urlAlias.map { "/" + $0 } ?? "" }
}
