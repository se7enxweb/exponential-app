// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ExponentialClient

/// The shared GraphQL documents of the repository (contract/graphql, spec 5.2), bundled with ExpCore so every
/// platform sends identical operations. `scripts/sync-contract.sh` copies them; CI fails when they differ.
public enum GraphQLDocuments {
    public static let files = ["content", "locations", "media", "session"]

    /// All documents of all files, joined: a request names the operation it runs.
    public static func all(bundle: Bundle? = nil) -> String {
        let bundle = bundle ?? .module
        return files.compactMap { name in
            bundle.url(forResource: name, withExtension: "graphql", subdirectory: "graphql")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }.joined(separator: "\n")
    }

    /// The text of one operation (with the fragments it would need, none so far), found by its name.
    public static func operation(_ name: String, in source: String) -> String? {
        // Split the source at top-level "query", "mutation" and "subscription" keywords.
        var operations: [String] = []
        var current = ""
        var depth = 0
        for line in source.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if depth == 0 && (trimmed.hasPrefix("query ") || trimmed.hasPrefix("mutation ") || trimmed.hasPrefix("subscription ")) {
                if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { operations.append(current) }
                current = ""
            }
            if depth == 0 && trimmed.hasPrefix("#") { continue }
            current += line + "\n"
            for ch in line {
                if ch == "{" { depth += 1 }
                if ch == "}" { depth -= 1 }
            }
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { operations.append(current) }
        return operations.first { op in
            let head = op.trimmingCharacters(in: .whitespacesAndNewlines)
            for keyword in ["query ", "mutation ", "subscription "] where head.hasPrefix(keyword) {
                let rest = head.dropFirst(keyword.count)
                let opName = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                return opName == name
            }
            return false
        }?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct GraphQLError: Error, Equatable, Sendable {
    public var message: String
    public var code: String?
    public var field: String?
    public var requestID: String?

    /// The AppError of spec section 15 for this error code.
    public var appError: AppError {
        switch code?.uppercased() {
        case "FORBIDDEN": return .forbidden
        case "NOT_FOUND": return .notFound
        case "UNAUTHENTICATED", "UNAUTHORIZED": return .unauthorized
        case "BAD_USER_INPUT": return .badInput(field: field, message: message)
        case "CONFLICT": return .conflict(message: message)
        case "RATE_LIMITED": return .rateLimited(retryAfter: nil)
        case "DISABLED", "INTROSPECTION_DISABLED", "MUTATIONS_DISABLED": return .disabled
        default: return .server(status: 200, requestID: requestID)
        }
    }
}

/// A file part of a GraphQL multipart request (spec E4, `uploadImage`).
public struct GraphQLUpload: Sendable {
    public var data: Data
    public var fileName: String
    public var mimeType: String
    /// The variable path the file goes to: "variables.file".
    public var variablePath: String

    public init(data: Data, fileName: String, mimeType: String, variablePath: String = "variables.file") {
        self.data = data
        self.fileName = fileName
        self.mimeType = mimeType
        self.variablePath = variablePath
    }
}

/// The thin GraphQL helper of spec 5.1: POST {site}/api/graphql with the shared documents, bearer token, errors
/// mapped to AppError. Mutations are never retried automatically (spec section 15).
public struct GraphQLClient: Sendable {
    public let site: SiteDescriptor
    let session: SessionManager
    let transport: HTTPTransport
    let documents: String

    public init(site: SiteDescriptor, session: SessionManager, transport: HTTPTransport = URLSessionTransport(),
                documents: String = GraphQLDocuments.all()) {
        self.site = site
        self.session = session
        self.transport = transport
        self.documents = documents
    }

    /// Runs an operation of the shared documents; returns `data`.
    public func run(_ operationName: String, variables: [String: JSONValue] = [:], upload: GraphQLUpload) async throws -> JSONValue {
        try await run(operationName, variables: variables, uploads: [upload])
    }

    public func run(_ operationName: String, variables: [String: JSONValue] = [:], uploads: [GraphQLUpload] = []) async throws -> JSONValue {
        guard let query = GraphQLDocuments.operation(operationName, in: documents) else {
            throw AppError.notSupported("GraphQL operation \(operationName)")
        }
        return try await execute(query: query, operationName: operationName, variables: variables, uploads: uploads)
    }

    public func execute(query: String, operationName: String?, variables: [String: JSONValue], uploads: [GraphQLUpload] = [],
                        retried: Bool = false) async throws -> JSONValue {
        let bearer = await session.bearer(for: site, forceRefresh: retried)
        var request = URLRequest(url: site.graphQLURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        if let siteaccess = site.siteaccess { request.setValue(siteaccess, forHTTPHeaderField: "X-Siteaccess") }

        var payload: [String: JSONValue] = ["query": .string(query), "variables": .dictionary(variables)]
        if let operationName { payload["operationName"] = .string(operationName) }

        if !uploads.isEmpty {
            var vars = variables
            for upload in uploads {
                // a top-level file variable is null in the operations part; nested ones are null already
                let parts = upload.variablePath.split(separator: ".")
                if parts.count == 2 { vars[String(parts[1])] = .null }
            }
            payload["variables"] = .dictionary(vars)
            let boundary = "exp-" + UUID().uuidString
            var map: [String: [String]] = [:]
            for (index, upload) in uploads.enumerated() { map[String(index)] = [upload.variablePath] }
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = Self.multipartBody(operations: try JSONEncoder().encode(JSONValue.dictionary(payload)),
                                                  map: try JSONEncoder().encode(map), uploads: uploads, boundary: boundary)
        } else {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(JSONValue.dictionary(payload))
        }

        let data: Data, response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch {
            throw AppError.from(error)
        }
        if response.statusCode == 401, bearer != nil, !retried, uploads.isEmpty,
           query.trimmingCharacters(in: .whitespaces).hasPrefix("query") {
            // A read may be repeated after a refresh; a mutation never is.
            return try await execute(query: query, operationName: operationName, variables: variables, retried: true)
        }
        let headers = (response.allHeaderFields as? [String: String]) ?? [:]
        guard let body = try? JSONDecoder().decode(JSONValue.self, from: data), case .dictionary(let object) = body else {
            throw AppError.from(status: response.statusCode >= 400 ? response.statusCode : 500, body: data, headers: headers)
        }
        if case .array(let errors)? = object["errors"], let first = errors.first, case .dictionary(let e) = first {
            var extensions: [String: JSONValue] = [:]
            if case .dictionary(let x)? = e["extensions"] { extensions = x }
            let error = GraphQLError(message: e["message"]?.stringValue ?? "",
                                     code: extensions["code"]?.stringValue,
                                     field: extensions["field"]?.stringValue,
                                     requestID: extensions["requestId"]?.stringValue)
            // partial data with errors: the caller gets the error, data is not trusted
            throw error.appError
        }
        guard (200..<300).contains(response.statusCode) else {
            throw AppError.from(status: response.statusCode, body: data, headers: headers)
        }
        return object["data"] ?? .null
    }

    static func multipartBody(operations: Data, map: Data, uploads: [GraphQLUpload], boundary: String) -> Data {
        var body = Data()
        func append(_ s: String) { body.append(Data(s.utf8)) }
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"operations\"\r\nContent-Type: application/json\r\n\r\n")
        body.append(operations)
        append("\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"map\"\r\nContent-Type: application/json\r\n\r\n")
        body.append(map)
        for (index, upload) in uploads.enumerated() {
            let safeName = upload.fileName.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
            append("\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"\(index)\"; filename=\"\(safeName)\"\r\nContent-Type: \(upload.mimeType)\r\n\r\n")
            body.append(upload.data)
        }
        append("\r\n--\(boundary)--\r\n")
        return body
    }
}
