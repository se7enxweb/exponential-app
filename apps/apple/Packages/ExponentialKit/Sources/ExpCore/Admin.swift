// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import ExponentialClient

/// The feature-set operations of Admin mode (spec A1–A6, 5.2), as plain HTTP + JSON until the contract carries
/// them (gap G1). Each answer is kept as JSON; the screens read the documented keys and show the rest as it came.
public struct AdminService: Sendable {
    public let operations: OperationsClient

    public init(operations: OperationsClient) {
        self.operations = operations
    }

    /// The set each screen needs; a screen whose set is off shows an explanation instead (spec section 15).
    public enum Screen: String, CaseIterable, Sendable {
        case dashboard, approvals, notifications, users, cache, system

        public var featureSet: String? {
            switch self {
            case .dashboard: return nil
            case .approvals: return "editorial"
            case .notifications: return "notifications"
            case .users: return "users"
            case .cache: return "cache"
            case .system: return "health"
            }
        }
    }

    // A1, A6
    public func healthStatus() async throws -> JSONValue { try await operations.get("health/status") }
    public func healthReady() async throws -> JSONValue { try await operations.get("health/ready") }

    // A2
    public func inbox(approverOnly: Bool = true) async throws -> JSONValue {
        try await operations.get("editorial/inbox", query: approverOnly ? ["role": "approver"] : [:])
    }
    public func approve(item: Int, comment: String?) async throws -> JSONValue {
        try await operations.post("editorial/approvals/\(item)/approve", body: comment.map { ["comment": .string($0)] } ?? [:])
    }
    public func reject(item: Int, comment: String?) async throws -> JSONValue {
        try await operations.post("editorial/approvals/\(item)/reject", body: comment.map { ["comment": .string($0)] } ?? [:])
    }
    public func comment(item: Int, text: String) async throws -> JSONValue {
        try await operations.post("editorial/approvals/\(item)/comments", body: ["text": .string(text)])
    }

    // A3
    public func notifications(unreadOnly: Bool, offset: Int = 0) async throws -> JSONValue {
        var query = ["limit": "50", "offset": String(offset)]
        if unreadOnly { query["state"] = "unread" }
        return try await operations.get("notifications/notifications", query: query)
    }
    public func unreadCount() async throws -> Int? {
        let answer = try await operations.get("notifications/unread-count")
        return answer["unread"]?.asInt ?? answer["count"]?.asInt ?? answer.asInt
    }
    public func markRead(_ id: Int, read: Bool = true) async throws -> JSONValue {
        try await operations.post("notifications/notifications/\(id)/read", body: ["read": .bool(read)])
    }
    public func markAllRead() async throws -> JSONValue { try await operations.post("notifications/read-all") }
    public func dismiss(_ id: Int) async throws -> JSONValue {
        try await operations.post("notifications/notifications/\(id)", method: "DELETE")
    }

    // A4
    public func users(query: String, offset: Int = 0) async throws -> JSONValue {
        var q = ["limit": "50", "offset": String(offset)]
        if !query.isEmpty { q["q"] = query }
        return try await operations.get("users", query: q)
    }
    public func user(_ id: Int) async throws -> JSONValue { try await operations.get("users/\(id)") }
    public func groups() async throws -> JSONValue { try await operations.get("users/groups") }

    // A5
    public func cacheStatus() async throws -> JSONValue { try await operations.get("cache/status") }
    public func purge(tags: [String], all: Bool, dryRun: Bool = false) async throws -> JSONValue {
        try await operations.post("cache/purge", body: ["tags": .array(tags.map(JSONValue.string)), "all": .bool(all), "dryRun": .bool(dryRun)])
    }

    // A1
    public func publishing(days: Int, now: Date = Date()) async throws -> JSONValue {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        let from = f.string(from: now.addingTimeInterval(-Double(days - 1) * 86400))
        return try await operations.get("analytics/publishing", query: ["from": from, "to": f.string(from: now)])
    }
    public func popular(limit: Int = 5) async throws -> JSONValue {
        try await operations.get("analytics/popular", query: ["limit": String(limit)])
    }

    /// The items of a list answer: `items`, else the answer itself when it is an array.
    public static func items(_ answer: JSONValue) -> [JSONValue] {
        answer["items"]?.arrayValue ?? answer.arrayValue ?? []
    }

    /// Total published in an analytics.publishing answer (days with counts, any of the documented shapes).
    public static func publishedTotal(_ answer: JSONValue) -> Int {
        if let total = answer["total"]?.asInt { return total }
        let days = answer["days"]?.arrayValue ?? items(answer)
        return days.reduce(0) { sum, day in sum + (day["count"]?.asInt ?? day["total"]?.asInt ?? 0) }
    }

    /// Overall health: "ok" unless a check failed.
    public static func healthIsOK(_ status: JSONValue) -> Bool? {
        if let s = status["status"]?.stringValue { return s.lowercased() == "ok" }
        guard let checks = status["checks"]?.arrayValue, !checks.isEmpty else { return nil }
        return checks.allSatisfy { $0["ok"]?.asBool ?? false }
    }

    /// The diagnostic summary A6 copies: versions, hashes, sets, checks; no secrets, no personal data.
    public static func diagnosticSummary(site: SiteDescriptor, version: APIVersion?, health: JSONValue?, sets: Set<String>) -> String {
        var lines = ["Site: \(site.baseURL.host ?? "")"]
        if let version {
            lines.append("Kernel: \(version.kernel)")
            lines.append("Siteaccess: \(version.siteaccess)")
            lines.append("API: \(version.api) (schema \(version.schemaHash))")
        }
        lines.append("Feature sets: " + (sets.isEmpty ? "none" : sets.sorted().joined(separator: ", ")))
        if let health {
            if let php = health["php"]?.stringValue { lines.append("PHP: \(php)") }
            for check in health["checks"]?.arrayValue ?? [] {
                if let name = check["name"]?.stringValue {
                    lines.append("Check \(name): " + ((check["ok"]?.asBool ?? false) ? "ok" : "failed"))
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// E7: versions, differences and drafts of an object through the set `editorial` (doc versions-and-editorial.md).
public struct EditorialService: Sendable {
    public let operations: OperationsClient

    public init(operations: OperationsClient) {
        self.operations = operations
    }

    public func versions(objectID: Int) async throws -> [JSONValue] {
        AdminService.items(try await operations.get("editorial/objects/\(objectID)/versions", query: ["limit": "50"]))
    }

    /// Per field: identifier, datatype, from, to, changed.
    public func diff(objectID: Int, from: Int, to: Int?, language: String? = nil) async throws -> JSONValue {
        var query = ["from": String(from)]
        if let to { query["to"] = String(to) }
        if let language { query["language"] = language }
        return try await operations.get("editorial/objects/\(objectID)/diff", query: query)
    }

    /// "Restore as new draft" of an archived version.
    public func createDraft(objectID: Int, fromVersion: Int, language: String?) async throws -> JSONValue {
        var body: [String: JSONValue] = ["fromVersion": .int(fromVersion)]
        if let language { body["language"] = .string(language) }
        return try await operations.post("editorial/objects/\(objectID)/drafts", body: body)
    }

    public func discard(objectID: Int, version: Int) async throws -> JSONValue {
        try await operations.post("editorial/objects/\(objectID)/versions/\(version)/discard")
    }
}
