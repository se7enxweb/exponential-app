// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ExponentialClient

/// Feature-set operations below `/api/content/v1/<set>/...` (spec 5.1): plain HTTP and JSON, not in the generated
/// client yet (spec gap G1). Answers are JSON values; the screens read what they need.
public struct OperationsClient: Sendable {
    public let site: SiteDescriptor
    let session: SessionManager
    let transport: HTTPTransport

    public init(site: SiteDescriptor, session: SessionManager, transport: HTTPTransport = URLSessionTransport()) {
        self.site = site
        self.session = session
        self.transport = transport
    }

    /// A query operation (GET). Lists are comma separated, as the kernel takes them.
    public func get(_ path: String, query: [String: String] = [:], retried: Bool = false) async throws -> JSONValue {
        var components = URLComponents(url: site.operationURL(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        return try await send(request, retried: retried, idempotent: true)
    }

    /// A mutation operation (POST, PUT or DELETE with a JSON body); never retried.
    public func post(_ path: String, body: [String: JSONValue] = [:], method: String = "POST") async throws -> JSONValue {
        var request = URLRequest(url: site.operationURL(path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(JSONValue.dictionary(body))
        return try await send(request, retried: false, idempotent: false)
    }

    private func send(_ original: URLRequest, retried: Bool, idempotent: Bool) async throws -> JSONValue {
        var request = original
        let bearer = await session.bearer(for: site, forceRefresh: retried)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        if let siteaccess = site.siteaccess { request.setValue(siteaccess, forHTTPHeaderField: "X-Siteaccess") }
        let data: Data, response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch {
            throw AppError.from(error)
        }
        if response.statusCode == 401, bearer != nil, !retried, idempotent {
            return try await send(original, retried: true, idempotent: idempotent)
        }
        let headers = (response.allHeaderFields as? [String: String]) ?? [:]
        guard (200..<300).contains(response.statusCode) else {
            throw AppError.from(status: response.statusCode, body: data, headers: headers)
        }
        if data.isEmpty { return .null }
        do {
            return try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            throw AppError.invalidResponse
        }
    }
}

/// Who is signed in and what the site offers (spec section 15): the GraphQL Session query, the feature sets of
/// `/operations`, and `access.check` when the set is on.
public struct SiteCapabilities: Equatable, Sendable {
    public struct User: Equatable, Sendable {
        public var id: Int
        public var login: String?
        public var name: String
        public var anonymous: Bool
    }

    public var user: User?
    public var siteaccessName: String?
    public var languages: [String]
    public var translations: [(code: String, name: String)]
    public var rootNodeID: Int?
    public var graphQLAvailable: Bool
    /// The feature sets switched on for this requester; empty when `/operations` answers 404.
    public var featureSets: Set<String>
    /// access.check answers per "module/function": yes, limited, no.
    public var functions: [String: String]
    /// editorial.capabilities when the set is on (DraftEditing, edit locks, upload limit, languages).
    public var editorial: EditorialCapabilities?

    public init(user: User? = nil, siteaccessName: String? = nil, languages: [String] = [],
                translations: [(code: String, name: String)] = [], rootNodeID: Int? = nil,
                graphQLAvailable: Bool = false, featureSets: Set<String> = [], functions: [String: String] = [:]) {
        self.user = user
        self.siteaccessName = siteaccessName
        self.languages = languages
        self.translations = translations
        self.rootNodeID = rootNodeID
        self.graphQLAvailable = graphQLAvailable
        self.featureSets = featureSets
        self.functions = functions
    }

    public static func == (a: SiteCapabilities, b: SiteCapabilities) -> Bool {
        a.user == b.user && a.siteaccessName == b.siteaccessName && a.languages == b.languages
            && a.translations.map(\.code) == b.translations.map(\.code) && a.rootNodeID == b.rootNodeID
            && a.graphQLAvailable == b.graphQLAvailable && a.featureSets == b.featureSets && a.functions == b.functions
            && a.editorial == b.editorial
    }

    public var isSignedIn: Bool { user.map { !$0.anonymous } ?? false }

    public func allows(_ function: String) -> Bool {
        guard let answer = functions[function] else { return false }
        return answer == "yes" || answer == "limited"
    }

    public static let editorFunctions = ["content/create", "content/edit"]
    public static let adminFunctions = ["setup/managecache", "setup/system_info", "user/read"]
    public static let adminSets: Set<String> = ["editorial", "notifications", "users", "cache", "health", "analytics"]

    /// Spec section 2: the modes this user can use on this site.
    public func availableModes(config: AppConfig.Modes) -> [AppMode] {
        var modes: [AppMode] = []
        if config.reader { modes.append(.reader) }
        if config.editor && editorAvailable { modes.append(.editor) }
        if config.admin && adminAvailable { modes.append(.admin) }
        return modes
    }

    public var editorAvailable: Bool {
        guard isSignedIn else { return false }
        if featureSets.contains("access") && !functions.isEmpty {
            return Self.editorFunctions.contains(where: allows)
        }
        return graphQLAvailable
    }

    public var adminAvailable: Bool {
        guard isSignedIn else { return false }
        if featureSets.contains("access") && !functions.isEmpty, Self.adminFunctions.contains(where: allows) { return true }
        return !featureSets.isDisjoint(with: Self.adminSets)
    }

    /// Reads the answer of the Session query of contract/graphql/session.graphql.
    public mutating func apply(session data: JSONValue) {
        if let user = data["currentUser"], let id = user["id"]?.asInt {
            self.user = User(id: id, login: user["login"]?.stringValue, name: user["name"]?.stringValue ?? "",
                             anonymous: user["anonymous"]?.asBool ?? true)
        }
        if let siteaccess = data["siteaccess"] {
            siteaccessName = siteaccess["name"]?.stringValue
            languages = siteaccess["languages"]?.arrayValue?.compactMap(\.stringValue) ?? []
            rootNodeID = siteaccess["rootNodeId"]?.asInt
        }
        translations = data["translations"]?.arrayValue?.compactMap { t in
            guard let code = t["code"]?.stringValue else { return nil }
            return (code, t["name"]?.stringValue ?? code)
        } ?? []
        graphQLAvailable = true
    }

    /// Reads the answer of `/operations`: `{"sets":[{"set":"health",...}], "operations":[...]}`.
    public mutating func apply(operations data: JSONValue) {
        featureSets = Set(data["sets"]?.arrayValue?.compactMap { $0["set"]?.stringValue } ?? [])
    }

    /// Reads the answer of `access.check`: `{"items":[{"module":"content","function":"create","access":"yes"}]}`.
    public mutating func apply(accessCheck data: JSONValue) {
        for item in data["items"]?.arrayValue ?? [] {
            guard let module = item["module"]?.stringValue, let function = item["function"]?.stringValue else { continue }
            functions["\(module)/\(function)"] = item["access"]?.stringValue ?? "no"
        }
    }

    /// Asks the site (spec section 15, "on site switch and every 30 minutes"). Parts that fail are left empty;
    /// only a site that cannot be reached at all throws.
    public static func discover(site: SiteDescriptor, session: SessionManager, transport: HTTPTransport = URLSessionTransport()) async throws -> SiteCapabilities {
        var result = SiteCapabilities()
        let graphQL = GraphQLClient(site: site, session: session, transport: transport)
        let operations = OperationsClient(site: site, session: session, transport: transport)
        var reachable = false
        do {
            result.apply(session: try await graphQL.run("Session"))
            reachable = true
        } catch AppError.offline {
            throw AppError.offline
        } catch {
            reachable = true
        }
        if let ops = try? await operations.get("operations") {
            result.apply(operations: ops)
        }
        if result.featureSets.contains("access"), result.isSignedIn,
           let check = try? await operations.get("access/check", query: ["functions": (editorFunctions + adminFunctions).joined(separator: ",")]) {
            result.apply(accessCheck: check)
        }
        if result.featureSets.contains("editorial") {
            result.editorial = await ContentWriter.editorialCapabilities(APIContext(site: site, session: session, transport: transport))
        }
        if !reachable { throw AppError.offline }
        return result
    }
}

public enum AppMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case reader, editor, admin
    public var id: String { rawValue }
}
