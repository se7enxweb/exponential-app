// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import ExponentialClient

/// A field of a content item as Reader shows it (spec section 4, R3: "each through its renderer").
///
/// The core contract sends every field as JSON of the datatype's own shape (RichText, Image, ContentReference ...)
/// without the datatype name, so the shape is recognised here; with the class contract the datatype decides.
public enum FieldValue: Equatable, Sendable {
    case text(String)
    case richText(html: String, text: String)
    case image(ImageValue)
    case relations([Reference])
    case link(url: URL, label: String?)
    case boolean(Bool)
    case number(Double)
    case date(Date)
    case tags([String])
    case selection([String])
    case email(String)
    case location(latitude: Double, longitude: Double, address: String?)
    /// A value the app has no renderer for: the text form, never dropped silently.
    case other(String)

    public struct ImageValue: Equatable, Sendable {
        public var url: URL
        public var alt: String?
        public var width: Int?
        public var height: Int?
        public var variations: [String: URL]

        /// The variation of an alias, else the original.
        public func url(alias: String?) -> URL {
            alias.flatMap { variations[$0] } ?? url
        }
    }

    public struct Reference: Equatable, Sendable, Identifiable {
        public var id: Int
        public var name: String
        public var classIdentifier: String
        public var mainLocationID: Int?
        public var url: String?
    }
}

/// Fields that never appear in the reading view: layout and SEO data of the site, not content.
public let readerHiddenFieldIdentifiers: Set<String> = [
    "metadata", "css_class", "url_text", "internal_redirect", "external_redirect", "show_children",
    "children_class_filter_include", "fetch_subtree", "page_limit", "grid_columns", "view_type",
    "honeypot_field_name", "honeypot_field_label", "gtm_event_prefix", "referer", "newsletter_1_group_ids",
    "sponsored_content_disclosure", "teaser_title", "teaser_intro", "teaser_image",
]

/// Datatypes that are never shown or edited (spec section 9: ezuser, ezpassword).
public let hiddenDatatypes: Set<String> = ["ezuser", "ezpassword"]

public enum FieldInterpreter {
    /// Interprets one field value; nil for an empty value (nothing to show).
    public static func interpret(_ value: JSONValue, datatype: String? = nil) -> FieldValue? {
        if let datatype, hiddenDatatypes.contains(datatype) { return nil }
        switch value {
        case .null:
            return nil
        case .bool(let b):
            return .boolean(b)
        case .int(let i):
            if datatype == "ezdate" || datatype == "ezdatetime" { return .date(Date(timeIntervalSince1970: TimeInterval(i))) }
            return .number(Double(i))
        case .double(let d):
            return .number(d)
        case .string(let s):
            return interpretString(s, datatype: datatype)
        case .array(let items):
            if items.isEmpty { return nil }
            let refs = items.compactMap(reference(from:))
            if refs.count == items.count { return .relations(refs) }
            // eztags as the contract sends it since 6.0.15 (<field>_tags): Tag objects with a keyword
            let keywords = items.compactMap { item -> String? in
                if case .dictionary(let d) = item, d["keyword"] != nil, d["mainTagId"] != nil || d["parentId"] != nil { return d["keyword"]?.stringValue }
                return nil
            }
            if !keywords.isEmpty && keywords.count == items.count { return .tags(keywords) }
            let strings = items.compactMap { item -> String? in
                if case .string(let s) = item { return s }
                if case .dictionary(let d) = item, case .string(let s)? = d["name"] ?? d["text"] ?? d["value"] ?? d["keyword"] { return s }
                return nil
            }
            if !strings.isEmpty { return .selection(strings) }
            return .other(items.map(describe).joined(separator: ", "))
        case .dictionary(let d):
            return interpretObject(d, datatype: datatype)
        }
    }

    static func interpretString(_ s: String, datatype: String?) -> FieldValue? {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        switch datatype {
        case "eztags"?: return .tags(tagKeywords(trimmed))
        case "ezemail"?: return .email(trimmed)
        case "ezkeyword"?: return .tags(trimmed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        default: break
        }
        if datatype == nil || datatype == "ezdate" || datatype == "ezdatetime" {
            if let date = parseISODate(trimmed) { return .date(date) }
        }
        if datatype == nil {
            let keywords = tagKeywords(trimmed)
            if !keywords.isEmpty, trimmed.contains("|#") { return .tags(keywords) }
            if let url = URL(string: trimmed), url.scheme == "http" || url.scheme == "https", !trimmed.contains(" ") {
                return .link(url: url, label: nil)
            }
        }
        return .text(trimmed)
    }

    static func interpretObject(_ d: [String: JSONValue], datatype: String?) -> FieldValue? {
        if d.keys.contains("html") || d.keys.contains("xml") {
            let html = d["html"]?.stringValue ?? ""
            let text = d["text"]?.stringValue ?? ""
            if html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
            return .richText(html: html, text: text)
        }
        if d.keys.contains("variations") || d.keys.contains("mimeType") && d.keys.contains("width") {
            guard let urlString = d["url"]?.stringValue, let url = URL(string: urlString) else { return nil }
            var variations: [String: URL] = [:]
            if case .array(let list)? = d["variations"] {
                for case .dictionary(let v) in list {
                    if let alias = v["alias"]?.stringValue, let s = v["url"]?.stringValue, let u = URL(string: s) {
                        variations[alias] = u
                    }
                }
            }
            return .image(.init(url: url, alt: d["alt"]?.stringValue, width: d["width"]?.asInt,
                                height: d["height"]?.asInt, variations: variations))
        }
        if let ref = reference(from: .dictionary(d)) { return .relations([ref]) }
        if let urlString = d["url"]?.stringValue, let url = URL(string: urlString), d.keys.contains("text") || d.count <= 2 {
            return .link(url: url, label: d["text"]?.stringValue)
        }
        if let lat = d["latitude"]?.asDouble, let lon = d["longitude"]?.asDouble {
            return .location(latitude: lat, longitude: lon, address: d["address"]?.stringValue)
        }
        if datatype == "ezkeyword" || datatype == "eztags", case .array(let list)? = d["keywords"] {
            return .tags(list.compactMap(\.stringValue))
        }
        return .other(describe(.dictionary(d)))
    }

    static func reference(from value: JSONValue) -> FieldValue.Reference? {
        guard case .dictionary(let d) = value, let id = d["id"]?.asInt, let name = d["name"]?.stringValue,
              let cls = d["classIdentifier"]?.stringValue else { return nil }
        return .init(id: id, name: name, classIdentifier: cls, mainLocationID: d["mainLocationId"]?.asInt, url: d["url"]?.stringValue)
    }

    /// The keywords of an eztags string value: `ids|#keywords|#parent ids|#locales`, each part n long.
    public static func tagKeywords(_ s: String) -> [String] {
        let parts = s.components(separatedBy: "|#")
        guard parts.count >= 4, parts.count % 4 == 0 else { return [] }
        let n = parts.count / 4
        guard parts[0..<n].allSatisfy({ Int($0) != nil }) else { return [] }
        return Array(parts[n..<(2 * n)])
    }

    public static func parseISODate(_ s: String) -> Date? {
        guard s.count >= 10, s.count <= 35, s.first?.isNumber == true, s.contains("-") else { return nil }
        let full = ISO8601DateFormatter()
        if let d = full.date(from: s) { return d }
        full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = full.date(from: s) { return d }
        let day = ISO8601DateFormatter()
        day.formatOptions = [.withFullDate]
        return s.count == 10 ? day.date(from: s) : nil
    }

    public static func describe(_ value: JSONValue) -> String {
        switch value {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .double(let d): return String(d)
        case .bool(let b): return b ? "true" : "false"
        case .null: return ""
        case .array(let a): return a.map(describe).joined(separator: ", ")
        case .dictionary(let d): return d.keys.sorted().compactMap { k in
            let v = describe(d[k]!)
            return v.isEmpty ? nil : "\(k): \(v)"
        }.joined(separator: "; ")
        }
    }

    /// A readable name for a field identifier when the class contract (and its field names) is not readable,
    /// as on sites with SchemaAccess for signed-in users only: full_intro -> Full intro.
    public static func humanize(_ identifier: String) -> String {
        let words = identifier.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        guard let first = words.first else { return identifier }
        return first.uppercased() + words.dropFirst()
    }
}

public extension JSONValue {
    /// Lenient readers: a number sent as a string or as the other numeric kind still reads.
    var asInt: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(exactly: d.rounded()) ?? Int(d)
        case .string(let s): return Int(s)
        default: return nil
        }
    }

    var asDouble: Double? {
        switch self {
        case .int(let i): return Double(i)
        case .double(let d): return d
        case .string(let s): return Double(s)
        default: return nil
        }
    }

    var asBool: Bool? {
        switch self {
        case .bool(let b): return b
        case .int(let i): return i != 0
        case .string(let s): return s == "1" || s.lowercased() == "true"
        default: return nil
        }
    }
}

/// The order of the keys of the "fields" object in a raw JSON answer. Swift dictionaries do not keep the order the
/// server sent, which is the class order; this scanner reads it from the bytes.
public enum JSONFieldOrder {
    public static func fieldKeys(in data: Data) -> [String] {
        let bytes = [UInt8](data)
        var i = 0
        var depth = 0
        // Find "fields" as a key at depth 1, then read the keys of its object at depth 2.
        while i < bytes.count {
            let b = bytes[i]
            if b == UInt8(ascii: "\"") {
                let (string, end) = readString(bytes, from: i)
                i = end
                if depth == 1, string == "fields", let open = nextObjectStart(bytes, from: i) {
                    return keys(bytes, objectStart: open)
                }
                continue
            }
            if b == UInt8(ascii: "{") || b == UInt8(ascii: "[") { depth += 1 }
            if b == UInt8(ascii: "}") || b == UInt8(ascii: "]") { depth -= 1 }
            i += 1
        }
        return []
    }

    private static func readString(_ bytes: [UInt8], from start: Int) -> (String, Int) {
        var i = start + 1
        var out = [UInt8]()
        while i < bytes.count, bytes[i] != UInt8(ascii: "\"") {
            if bytes[i] == UInt8(ascii: "\\"), i + 1 < bytes.count { out.append(bytes[i]); i += 1 }
            out.append(bytes[i])
            i += 1
        }
        return (String(decoding: out, as: UTF8.self), i + 1)
    }

    private static func nextObjectStart(_ bytes: [UInt8], from start: Int) -> Int? {
        var i = start
        while i < bytes.count {
            switch bytes[i] {
            case UInt8(ascii: ":"), 0x20, 0x0A, 0x0D, 0x09: i += 1
            case UInt8(ascii: "{"): return i
            default: return nil
            }
        }
        return nil
    }

    private static func keys(_ bytes: [UInt8], objectStart: Int) -> [String] {
        var result: [String] = []
        var i = objectStart + 1
        var depth = 0
        var expectKey = true
        while i < bytes.count {
            let b = bytes[i]
            if b == UInt8(ascii: "\"") {
                let (string, end) = readString(bytes, from: i)
                if depth == 0 && expectKey { result.append(string); expectKey = false }
                i = end
                continue
            }
            switch b {
            case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                if depth == 0 { return result }
                depth -= 1
            case UInt8(ascii: ","): if depth == 0 { expectKey = true }
            default: break
            }
            i += 1
        }
        return result
    }
}
