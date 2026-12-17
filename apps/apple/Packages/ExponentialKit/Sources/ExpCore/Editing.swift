// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import ExponentialClient

/// The value of one field in the editor (spec section 9), in a form the editors bind to, and its encoding as a
/// GraphQL FieldInput in the datatype's string format (kernel doc/eng-us/headless/datatypes.md, "Writing fields").
public enum EditorValue: Codable, Equatable, Sendable {
    case text(String)
    /// Simple HTML (format: HTML).
    case richText(String)
    case integer(Int?)
    case decimal(Double?)
    case boolean(Bool)
    case date(Date?)
    case dateTime(Date?)
    /// Seconds since midnight.
    case time(Int?)
    case url(String, label: String)
    /// Option names, as the kernel writes ezselection.
    case selection([String])
    case relation(Int?)
    case relations([Int])
    case keywords([String])
    /// A new file for an ezimage / ezbinaryfile / ezmedia field (sent as an upload), or nil to keep what is stored.
    case file(PendingUpload?, alt: String)
    /// A datatype without an editor: shown read-only, never written (spec: the Generic editor).
    case unsupported(String)

    public struct PendingUpload: Codable, Equatable, Sendable {
        public var fileName: String
        public var mimeType: String
        /// The file in the app's own storage (drafts survive a restart).
        public var localPath: String

        public init(fileName: String, mimeType: String, localPath: String) {
            self.fileName = fileName
            self.mimeType = mimeType
            self.localPath = localPath
        }
    }

    public static let coreDatatypes: Set<String> = [
        "ezstring", "eztext", "ezxmltext", "ezinteger", "ezfloat", "ezboolean", "ezdate", "ezdatetime", "eztime",
        "ezemail", "ezurl", "ezimage", "ezbinaryfile", "ezmedia", "ezselection", "ezobjectrelation",
        "ezobjectrelationlist", "ezkeyword", "ezisbn",
    ]

    /// An empty value for a new object.
    public static func empty(datatype: String) -> EditorValue {
        switch datatype {
        case "ezstring", "eztext", "ezemail", "ezisbn": return .text("")
        case "ezxmltext", "ezrichtext": return .richText("")
        case "ezinteger": return .integer(nil)
        case "ezfloat": return .decimal(nil)
        case "ezboolean": return .boolean(false)
        case "ezdate": return .date(nil)
        case "ezdatetime": return .dateTime(nil)
        case "eztime": return .time(nil)
        case "ezurl": return .url("", label: "")
        case "ezselection": return .selection([])
        case "ezobjectrelation": return .relation(nil)
        case "ezobjectrelationlist": return .relations([])
        case "ezkeyword": return .keywords([])
        case "ezimage", "ezbinaryfile", "ezmedia": return .file(nil, alt: "")
        default: return .unsupported("")
        }
    }

    /// The editor value of a stored field as the core contract reads it.
    public static func from(_ json: JSONValue?, datatype: String) -> EditorValue {
        guard let json, json != .null else { return empty(datatype: datatype) }
        switch datatype {
        case "ezstring", "eztext", "ezemail", "ezisbn":
            return .text(json.stringValue ?? "")
        case "ezxmltext", "ezrichtext":
            return .richText(json["html"]?.stringValue ?? json.stringValue ?? "")
        case "ezinteger":
            return .integer(json.asInt)
        case "ezfloat":
            return .decimal(json.asDouble)
        case "ezboolean":
            return .boolean(json.asBool ?? false)
        case "ezdate", "ezdatetime":
            let date: Date? = json.stringValue.flatMap(FieldInterpreter.parseISODate)
                ?? json.asInt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
            return datatype == "ezdate" ? .date(date) : .dateTime(date)
        case "eztime":
            if let s = json.stringValue {
                let parts = s.split(separator: ":").compactMap { Int($0) }
                if parts.count >= 2 { return .time(parts[0] * 3600 + parts[1] * 60 + (parts.count > 2 ? parts[2] : 0)) }
            }
            return .time(json.asInt)
        case "ezurl":
            return .url(json["url"]?.stringValue ?? json.stringValue ?? "", label: json["text"]?.stringValue ?? "")
        case "ezselection":
            let names = json.arrayValue?.compactMap { $0["name"]?.stringValue ?? $0.stringValue } ?? []
            return .selection(names)
        case "ezobjectrelation":
            return .relation(json["id"]?.asInt ?? json.asInt)
        case "ezobjectrelationlist":
            return .relations(json.arrayValue?.compactMap { $0["id"]?.asInt ?? $0.asInt } ?? [])
        case "ezkeyword":
            if let list = json.arrayValue { return .keywords(list.compactMap(\.stringValue)) }
            return .keywords((json.stringValue ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        case "ezimage", "ezbinaryfile", "ezmedia":
            return .file(nil, alt: json["alt"]?.stringValue ?? "")
        default:
            return .unsupported(FieldInterpreter.describe(json))
        }
    }

    /// The editor value of a draft's stored data (editorial.drafts.form: data_text, data_int, data_float).
    public static func fromForm(datatype: String, text: String?, int: Int?, float: Double?) -> EditorValue {
        switch datatype {
        case "ezstring", "eztext", "ezemail", "ezisbn": return .text(text ?? "")
        case "ezxmltext", "ezrichtext": return .richText(KernelXML.html(fromStored: text ?? ""))
        case "ezinteger": return .integer(int)
        case "ezfloat": return .decimal(float)
        case "ezboolean": return .boolean((int ?? 0) != 0)
        case "ezdate": return .date(int.flatMap { $0 > 0 ? Date(timeIntervalSince1970: TimeInterval($0)) : nil })
        case "ezdatetime": return .dateTime(int.flatMap { $0 > 0 ? Date(timeIntervalSince1970: TimeInterval($0)) : nil })
        case "eztime": return .time(int)
        case "ezurl": return .url(text ?? "", label: "")
        case "ezkeyword": return .keywords((text ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        case "ezobjectrelation": return .relation(int.flatMap { $0 > 0 ? $0 : nil })
        case "ezobjectrelationlist": return .relations([])
        case "ezselection": return .selection([])
        case "ezimage", "ezbinaryfile", "ezmedia": return .file(nil, alt: "")
        default: return .unsupported(text ?? "")
        }
    }

    /// True when nothing is entered (for the required check before sending).
    public var isEmpty: Bool {
        switch self {
        case .text(let s), .richText(let s): return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .integer(let v): return v == nil
        case .decimal(let v): return v == nil
        case .boolean: return false
        case .date(let d), .dateTime(let d): return d == nil
        case .time(let t): return t == nil
        case .url(let u, _): return u.isEmpty
        case .selection(let s): return s.isEmpty
        case .relation(let r): return r == nil
        case .relations(let r): return r.isEmpty
        case .keywords(let k): return k.isEmpty
        case .file(let upload, _): return upload == nil
        case .unsupported: return true
        }
    }

    /// The FieldInput of this value, or nil when nothing is to be written (an unsupported datatype, a file field
    /// without a new file).
    public func fieldInput(identifier: String) -> FieldInputPayload? {
        func plain(_ value: String) -> FieldInputPayload { FieldInputPayload(identifier: identifier, value: value) }
        switch self {
        case .text(let s): return plain(s)
        case .richText(let html): return FieldInputPayload(identifier: identifier, value: html, format: "HTML")
        case .integer(let v): return plain(v.map(String.init) ?? "")
        case .decimal(let v): return plain(v.map { Self.decimalString($0) } ?? "")
        case .boolean(let b): return plain(b ? "1" : "0")
        case .date(let d), .dateTime(let d): return plain(d.map { String(Int($0.timeIntervalSince1970)) } ?? "")
        case .time(let t):
            guard let t else { return plain("") }
            return plain(String(format: "%02d:%02d:%02d", t / 3600, (t / 60) % 60, t % 60))
        case .url(let url, let label): return plain(label.isEmpty ? url : "\(url)|\(label)")
        case .selection(let names): return plain(names.joined(separator: "|"))
        case .relation(let id): return plain(id.map(String.init) ?? "")
        case .relations(let ids): return plain(ids.map(String.init).joined(separator: "-"))
        case .keywords(let words): return plain(words.joined(separator: ", "))
        case .file(let upload, let alt):
            guard let upload else { return nil }
            return FieldInputPayload(identifier: identifier, value: alt.isEmpty ? upload.fileName : alt, upload: upload)
        case .unsupported: return nil
        }
    }

    /// "3.5": always a dot, no grouping, whatever the locale (spec section 9).
    static func decimalString(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return String(Int(value)) }
        return String(value)
    }
}

/// One FieldInput of a mutation; `upload` files go into the multipart body.
public struct FieldInputPayload: Equatable, Sendable {
    public var identifier: String
    public var value: String
    public var format: String?
    public var upload: EditorValue.PendingUpload?

    public init(identifier: String, value: String, format: String? = nil, upload: EditorValue.PendingUpload? = nil) {
        self.identifier = identifier
        self.value = value
        self.format = format
        self.upload = upload
    }

    public var json: JSONValue {
        var d: [String: JSONValue] = ["identifier": .string(identifier), "value": .string(value)]
        if let format { d["format"] = .string(format) }
        if upload != nil { d["upload"] = .null }
        return .dictionary(d)
    }
}

/// A draft the editor keeps on the device (spec E1, E3: autosave, never lose typing). Spec 5.3 `DraftRef` is its
/// summary.
public struct LocalDraft: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var siteID: String
    /// Nil until the server object exists (new content is created at the first save).
    public var contentID: Int?
    public var parentLocationID: Int?
    public var classIdentifier: String
    public var className: String
    public var language: String?
    public var name: String
    public var values: [String: EditorValue]
    /// The server's draft version once saved there.
    public var serverVersion: Int?
    /// The published version the edit started from, for publishDraft's expectedVersion.
    public var baseVersion: Int?
    /// "app-<uuid>": a retry of a lost create answer is refused instead of duplicated (spec section 15).
    public var remoteID: String
    public var modified: Date
    /// Changes since the last save to the server.
    public var hasUnsentChanges: Bool
    /// A save waiting for a connection (spec section 8).
    public var pendingSave: Bool
    /// A new translation of an existing object into `language` (spec E6): the first write is translateContent.
    public var isTranslation: Bool {
        get { translation ?? false }
        set { translation = newValue }
    }
    /// Optional so drafts saved by earlier versions still decode.
    var translation: Bool?
    /// Opened from the site's list of my drafts: its values come from the draft's edit form.
    public var fromServerDraft: Bool {
        get { serverDraft ?? false }
        set { serverDraft = newValue }
    }
    var serverDraft: Bool?

    public init(siteID: String, contentID: Int? = nil, parentLocationID: Int?, classIdentifier: String, className: String,
                language: String?, name: String = "", values: [String: EditorValue] = [:], baseVersion: Int? = nil) {
        id = UUID()
        self.siteID = siteID
        self.contentID = contentID
        self.parentLocationID = parentLocationID
        self.classIdentifier = classIdentifier
        self.className = className
        self.language = language
        self.name = name
        self.values = values
        self.baseVersion = baseVersion
        remoteID = "app-" + id.uuidString.lowercased()
        modified = Date()
        hasUnsentChanges = true
        pendingSave = false
    }
}

/// The outcome of a write (spec E3: PUBLISHED, PENDING, CANCELLED, DRAFT).
public struct WriteResult: Equatable, Sendable {
    public enum Status: String, Sendable {
        case published = "PUBLISHED", draft = "DRAFT", pending = "PENDING", cancelled = "CANCELLED", done = "DONE"
        case trashed = "TRASHED", deleted = "DELETED"
    }

    public var status: Status
    public var contentID: Int?
    public var nodeID: Int?
    public var version: Int?

    public init(status: Status, contentID: Int?, nodeID: Int?, version: Int?) {
        self.status = status
        self.contentID = contentID
        self.nodeID = nodeID
        self.version = version
    }

    init(_ result: EditorialContentResult) {
        self.init(status: Status(rawValue: result.status.rawValue) ?? .done, contentID: result.contentId, nodeID: result.nodeId, version: result.version)
    }

    init?(_ json: JSONValue?) {
        guard let json, let raw = json["status"]?.stringValue, let status = Status(rawValue: raw) else { return nil }
        self.init(status: status, contentID: json["contentId"]?.asInt, nodeID: json["nodeId"]?.asInt, version: json["version"]?.asInt)
    }
}

/// The writes of Editor mode through the shared GraphQL documents (spec 5.2, E3, E5).
public struct ContentWriter: Sendable {
    let graphQL: GraphQLClient
    /// The generated operations of the contract; with `capabilities` set (the site answers editorial.capabilities)
    /// the writes that have one go through them, otherwise through the shared GraphQL documents (older kernels, or
    /// the set editorial switched off).
    let api: APIContext?
    public let capabilities: EditorialCapabilities?
    /// Reads a stored upload; injected so tests need no files.
    let readFile: @Sendable (String) throws -> Data

    public init(graphQL: GraphQLClient, api: APIContext? = nil, capabilities: EditorialCapabilities? = nil,
                readFile: @escaping @Sendable (String) throws -> Data = { try Data(contentsOf: URL(fileURLWithPath: $0)) }) {
        self.graphQL = graphQL
        self.api = api
        self.capabilities = capabilities
        self.readFile = readFile
    }

    /// The contract's editorial operations are there.
    var rest: APIContext? { capabilities == nil ? nil : api }

    /// Reads what a site offers for editing; nil when the set editorial is off or the kernel predates it.
    public static func editorialCapabilities(_ api: APIContext) async -> EditorialCapabilities? {
        try? await api.call { try await EditorialAPI.editorialCapabilities(apiConfiguration: $0) }
    }

    static func editorialFields(_ fields: [FieldInputPayload]) -> [EditorialField] {
        fields.map { EditorialField(identifier: $0.identifier, value: $0.value, format: $0.format.flatMap(EditorialField.Format.init(rawValue:)) ?? .raw) }
    }

    /// The FieldInputs of a draft, in the order of `fieldOrder`.
    public static func fieldInputs(_ draft: LocalDraft, fieldOrder: [String]) -> [FieldInputPayload] {
        let order = fieldOrder.isEmpty ? draft.values.keys.sorted() : fieldOrder
        return order.compactMap { id in draft.values[id]?.fieldInput(identifier: id) }
    }

    private func run(_ operation: String, variables: [String: JSONValue], fields: [FieldInputPayload], resultKey: String) async throws -> WriteResult {
        var vars = variables
        vars["fields"] = .array(fields.map(\.json))
        let uploads = try fields.enumerated().compactMap { index, field -> GraphQLUpload? in
            guard let upload = field.upload else { return nil }
            return GraphQLUpload(data: try readFile(upload.localPath), fileName: upload.fileName, mimeType: upload.mimeType,
                                 variablePath: "variables.fields.\(index).upload")
        }
        let data = try await graphQL.run(operation, variables: vars, uploads: uploads)
        guard let result = WriteResult(data[resultKey]) else { throw AppError.invalidResponse }
        return result
    }

    public func create(_ draft: LocalDraft, fieldOrder: [String], publish: Bool) async throws -> WriteResult {
        guard let parent = draft.parentLocationID else { throw AppError.badInput(field: nil, message: "") }
        let fields = Self.fieldInputs(draft, fieldOrder: fieldOrder)
        if let rest, fields.allSatisfy({ $0.upload == nil }) {
            let request = EditorialContentCreateRequest(parentNodeId: parent, classIdentifier: draft.classIdentifier,
                                                        fields: Self.editorialFields(fields), language: draft.language,
                                                        remoteId: draft.remoteID, publish: publish)
            return WriteResult(try await rest.call { try await EditorialAPI.editorialContentCreate(editorialContentCreateRequest: request, apiConfiguration: $0) })
        }
        var vars: [String: JSONValue] = [
            "parentId": .int(parent), "classIdentifier": .string(draft.classIdentifier),
            "remoteId": .string(draft.remoteID), "publish": .bool(publish),
        ]
        if let language = draft.language { vars["language"] = .string(language) }
        return try await run("CreateContent", variables: vars, fields: fields, resultKey: "createContent")
    }

    public func update(_ draft: LocalDraft, fieldOrder: [String], publish: Bool) async throws -> WriteResult {
        guard let id = draft.contentID else { throw AppError.badInput(field: nil, message: "") }
        var vars: [String: JSONValue] = ["id": .int(id), "publish": .bool(publish)]
        if let language = draft.language { vars["language"] = .string(language) }
        return try await run("UpdateContent", variables: vars, fields: Self.fieldInputs(draft, fieldOrder: fieldOrder), resultKey: "updateContent")
    }

    /// E6: a new translation, prefilled from the main language, as a draft or published.
    public func translate(_ draft: LocalDraft, fieldOrder: [String], publish: Bool) async throws -> WriteResult {
        guard let id = draft.contentID, let language = draft.language else { throw AppError.badInput(field: nil, message: "") }
        let fields = Self.fieldInputs(draft, fieldOrder: fieldOrder)
        if let rest, fields.allSatisfy({ $0.upload == nil }) {
            let request = EditorialTranslationAddRequest(fields: Self.editorialFields(fields), publish: publish)
            return WriteResult(try await rest.call {
                try await EditorialAPI.editorialTranslationAdd(objectId: id, language: language, editorialTranslationAddRequest: request, apiConfiguration: $0)
            })
        }
        let vars: [String: JSONValue] = ["id": .int(id), "language": .string(language), "publish": .bool(publish)]
        return try await run("TranslateContent", variables: vars, fields: fields, resultKey: "translateContent")
    }

    public func updateDraft(_ draft: LocalDraft, fieldOrder: [String]) async throws -> WriteResult {
        guard let id = draft.contentID, let version = draft.serverVersion else { throw AppError.badInput(field: nil, message: "") }
        var vars: [String: JSONValue] = ["id": .int(id), "version": .int(version)]
        if let language = draft.language { vars["language"] = .string(language) }
        return try await run("UpdateDraft", variables: vars, fields: Self.fieldInputs(draft, fieldOrder: fieldOrder), resultKey: "updateDraft")
    }

    public func publishDraft(contentID: Int, version: Int, expectedVersion: Int?) async throws -> WriteResult {
        // The contract's publish has no expectedVersion; a publish that must detect a newer version uses GraphQL.
        if let rest, expectedVersion == nil {
            let result = try await rest.call { try await EditorialAPI.editorialDraftsPublish(objectId: contentID, version: version, apiConfiguration: $0) }
            return WriteResult(status: WriteResult.Status(rawValue: result.status.rawValue.uppercased()) ?? .draft,
                               contentID: result.objectId, nodeID: nil, version: result.version)
        }
        var vars: [String: JSONValue] = ["id": .int(contentID), "version": .int(version)]
        if let expectedVersion { vars["expectedVersion"] = .int(expectedVersion) }
        let data = try await graphQL.run("PublishDraft", variables: vars)
        guard let result = WriteResult(data["publishDraft"]) else { throw AppError.invalidResponse }
        return result
    }

    /// Discards a draft. The contract's operation works without DraftEditing; GraphQL's discardDraft needs it.
    public func discardDraft(contentID: Int, version: Int) async throws -> WriteResult {
        if let rest {
            let result = try await rest.call { try await EditorialAPI.editorialDraftsDiscard(objectId: contentID, version: version, apiConfiguration: $0) }
            return WriteResult(status: .deleted, contentID: result.objectId, nodeID: nil, version: result.version)
        }
        let data = try await graphQL.run("DiscardDraft", variables: ["id": .int(contentID), "version": .int(version)])
        guard let result = WriteResult(data["discardDraft"]) else { throw AppError.invalidResponse }
        return result
    }

    /// E1: the drafts of the requester across all objects (gap G3), newest first.
    public func myDrafts(limit: Int = 50) async throws -> [EditorialMyDraft] {
        guard let rest else { throw AppError.notSupported("editorial.myDrafts") }
        return try await rest.call { try await EditorialAPI.editorialMyDrafts(limit: limit, apiConfiguration: $0) }.items
    }

    /// The stored values of a server draft (its edit form), for resuming it in the editor.
    public func draftValues(contentID: Int, version: Int, language: String?) async throws -> [String: EditorValue] {
        guard let rest else { throw AppError.notSupported("editorial.drafts.form") }
        let form = try await rest.call {
            try await EditorialAPI.editorialDraftsForm(objectId: contentID, version: version, language: language, apiConfiguration: $0)
        }
        var values: [String: EditorValue] = [:]
        for field in form.fields where !field.hidden {
            values[field.identifier] = EditorValue.fromForm(datatype: field.datatype, text: field.dataText, int: field.dataInt, float: field.dataFloat)
        }
        return values
    }

    /// A short-lived token to read a version with preview(token:) (spec E3, Preview).
    public func previewToken(contentID: Int, version: Int, language: String?) async throws -> String {
        if let rest {
            let request = EditorialPreviewTokenRequest(language: language, ttl: 1800)
            return try await rest.call {
                try await EditorialAPI.editorialPreviewToken(objectId: contentID, version: version, editorialPreviewTokenRequest: request, apiConfiguration: $0)
            }.token
        }
        var vars: [String: JSONValue] = ["id": .int(contentID), "version": .int(version), "ttl": .int(1800)]
        if let language { vars["language"] = .string(language) }
        let data = try await graphQL.run("CreatePreviewToken", variables: vars)
        guard let token = data["createPreviewToken"]?["token"]?.stringValue else { throw AppError.invalidResponse }
        return token
    }

    // MARK: Locations (E5)

    public func hide(nodeID: Int) async throws -> WriteResult {
        if let rest { return WriteResult(try await rest.call { try await EditorialAPI.editorialLocationHide(nodeId: nodeID, apiConfiguration: $0) }) }
        return try await nodeAction("HideContent", "hideContent", ["nodeId": .int(nodeID)])
    }

    public func reveal(nodeID: Int) async throws -> WriteResult {
        if let rest { return WriteResult(try await rest.call { try await EditorialAPI.editorialLocationReveal(nodeId: nodeID, apiConfiguration: $0) }) }
        return try await nodeAction("RevealContent", "revealContent", ["nodeId": .int(nodeID)])
    }

    public func trash(nodeID: Int) async throws -> WriteResult {
        if let rest {
            return WriteResult(try await rest.call {
                try await EditorialAPI.editorialLocationRemove(nodeId: nodeID, editorialLocationRemoveRequest: EditorialLocationRemoveRequest(moveToTrash: true), apiConfiguration: $0)
            })
        }
        return try await nodeAction("DeleteLocation", "deleteContent", ["nodeId": .int(nodeID), "trash": .bool(true)])
    }

    public func move(nodeID: Int, to parentID: Int) async throws -> WriteResult {
        if let rest {
            return WriteResult(try await rest.call {
                try await EditorialAPI.editorialLocationMove(nodeId: nodeID, editorialLocationMoveRequest: EditorialLocationMoveRequest(newParentNodeId: parentID), apiConfiguration: $0)
            })
        }
        return try await nodeAction("MoveContent", "moveContent", ["nodeId": .int(nodeID), "newParentId": .int(parentID)])
    }

    public func addLocation(contentID: Int, parentID: Int) async throws -> WriteResult {
        if let rest {
            return WriteResult(try await rest.call {
                try await EditorialAPI.editorialLocationAdd(objectId: contentID, editorialLocationAddRequest: EditorialLocationAddRequest(parentNodeId: parentID), apiConfiguration: $0)
            })
        }
        return try await nodeAction("AddLocation", "addLocation", ["id": .int(contentID), "parentId": .int(parentID)])
    }

    private func nodeAction(_ operation: String, _ key: String, _ variables: [String: JSONValue]) async throws -> WriteResult {
        let data = try await graphQL.run(operation, variables: variables)
        guard let result = WriteResult(data[key]) else { throw AppError.invalidResponse }
        return result
    }

    // MARK: Media (E4)

    public func uploadImage(data: Data, fileName: String, mimeType: String, parentID: Int, name: String?, alt: String?,
                            language: String?) async throws -> WriteResult {
        var vars: [String: JSONValue] = ["parentId": .int(parentID), "publish": .bool(true)]
        if let name, !name.isEmpty { vars["name"] = .string(name) }
        if let alt { vars["alt"] = .string(alt) }
        if let language { vars["language"] = .string(language) }
        let result = try await graphQL.run("UploadImage", variables: vars,
                                           uploads: [GraphQLUpload(data: data, fileName: fileName, mimeType: mimeType)])
        guard let write = WriteResult(result["uploadImage"]) else { throw AppError.invalidResponse }
        return write
    }
}

/// The kernel's stored rich text XML as the simple HTML the editor and the renderer read.
public enum KernelXML {
    public static func html(fromStored xml: String) -> String {
        guard xml.contains("<section") || xml.contains("<paragraph") else { return xml }
        var s = xml
        if let r = s.range(of: "?>") { s = String(s[r.upperBound...]) }
        let map: [(String, String)] = [
            ("<paragraph>", "<p>"), ("</paragraph>", "</p>"), ("<emphasize>", "<em>"), ("</emphasize>", "</em>"),
            ("<strong>", "<strong>"), ("</strong>", "</strong>"), ("<line>", ""), ("</line>", "<br/>"),
        ]
        for (a, b) in map { s = s.replacingOccurrences(of: a, with: b) }
        // headers carry a level in the section depth; the editor offers H2 to H4
        s = s.replacingOccurrences(of: #"<header[^>]*>"#, with: "<h2>", options: .regularExpression)
            .replacingOccurrences(of: "</header>", with: "</h2>")
            .replacingOccurrences(of: #"<paragraph [^>]*>"#, with: "<p>", options: .regularExpression)
            .replacingOccurrences(of: #"</?section[^>]*>"#, with: "", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
