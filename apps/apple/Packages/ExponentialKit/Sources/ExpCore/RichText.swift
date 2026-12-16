// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Rich text as blocks for a native renderer (spec section 10): no web view. The HTML form of the core contract's
/// RichText is parsed into this model; unknown tags keep their text.
public enum RichBlock: Equatable, Sendable {
    case paragraph([RichInline])
    case heading(level: Int, [RichInline])
    case list(ordered: Bool, items: [[RichBlock]])
    case quote([RichBlock])
    case code(String)
    case image(src: String, alt: String?, caption: [RichInline]?)
    case table(rows: [[[RichInline]]], headerRows: Int)
    case rule
}

public struct RichInline: Equatable, Sendable {
    public struct Style: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let bold = Style(rawValue: 1)
        public static let italic = Style(rawValue: 2)
        public static let underline = Style(rawValue: 4)
        public static let strike = Style(rawValue: 8)
        public static let code = Style(rawValue: 16)
        public static let superscript = Style(rawValue: 32)
        public static let `subscript` = Style(rawValue: 64)
    }

    public var text: String
    public var style: Style
    public var link: String?

    public init(_ text: String, style: Style = [], link: String? = nil) {
        self.text = text
        self.style = style
        self.link = link
    }
}

public enum RichTextParser {
    // MARK: Tokenizer

    enum Token: Equatable {
        case open(String, [String: String])
        case close(String)
        case selfClosing(String, [String: String])
        case text(String)
    }

    static let voidElements: Set<String> = ["br", "img", "hr", "input", "meta", "link", "source", "col", "wbr", "embed"]
    static let skippedElements: Set<String> = ["script", "style", "noscript", "iframe", "object", "template", "svg", "form", "button", "select", "textarea"]

    static func tokenize(_ html: String) -> [Token] {
        var tokens: [Token] = []
        let chars = Array(html.unicodeScalars)
        var i = 0
        var text = String.UnicodeScalarView()
        func flush() {
            if !text.isEmpty { tokens.append(.text(decodeEntities(String(text)))); text = String.UnicodeScalarView() }
        }
        while i < chars.count {
            let c = chars[i]
            if c == "<" {
                // comment
                if i + 3 < chars.count, chars[i + 1] == "!", chars[i + 2] == "-", chars[i + 3] == "-" {
                    flush()
                    var j = i + 4
                    while j + 2 < chars.count, !(chars[j] == "-" && chars[j + 1] == "-" && chars[j + 2] == ">") { j += 1 }
                    i = min(j + 3, chars.count)
                    continue
                }
                var j = i + 1
                var quote: Unicode.Scalar?
                while j < chars.count {
                    let d = chars[j]
                    if let q = quote { if d == q { quote = nil } } else if d == "\"" || d == "'" { quote = d } else if d == ">" { break }
                    j += 1
                }
                guard j < chars.count else { text.append(c); i += 1; continue }
                let inner = String(String.UnicodeScalarView(chars[(i + 1)..<j])).trimmingCharacters(in: .whitespacesAndNewlines)
                i = j + 1
                if inner.hasPrefix("!") || inner.hasPrefix("?") { continue }
                flush()
                if inner.hasPrefix("/") {
                    tokens.append(.close(String(inner.dropFirst()).trimmingCharacters(in: .whitespaces).lowercased()))
                    continue
                }
                var body = inner
                var selfClosing = false
                if body.hasSuffix("/") { selfClosing = true; body.removeLast() }
                let (name, attributes) = parseTag(body)
                guard !name.isEmpty else { continue }
                if skippedElements.contains(name) && !selfClosing {
                    // drop everything up to the matching close tag
                    let closing = Array("</\(name)".unicodeScalars)
                    var k = i
                    while k + closing.count <= chars.count {
                        let slice = String(String.UnicodeScalarView(chars[k..<(k + closing.count)])).lowercased()
                        if slice == String(String.UnicodeScalarView(closing)) { break }
                        k += 1
                    }
                    while k < chars.count, chars[k] != ">" { k += 1 }
                    i = min(k + 1, chars.count)
                    continue
                }
                tokens.append(selfClosing || voidElements.contains(name) ? .selfClosing(name, attributes) : .open(name, attributes))
            } else {
                text.append(c)
                i += 1
            }
        }
        flush()
        return tokens
    }

    static func parseTag(_ body: String) -> (String, [String: String]) {
        let scalars = Array(body.unicodeScalars)
        var i = 0
        var name = ""
        while i < scalars.count, !CharacterSet.whitespacesAndNewlines.contains(scalars[i]) { name.unicodeScalars.append(scalars[i]); i += 1 }
        var attributes: [String: String] = [:]
        while i < scalars.count {
            while i < scalars.count, CharacterSet.whitespacesAndNewlines.contains(scalars[i]) { i += 1 }
            var key = ""
            while i < scalars.count, scalars[i] != "=", !CharacterSet.whitespacesAndNewlines.contains(scalars[i]) { key.unicodeScalars.append(scalars[i]); i += 1 }
            while i < scalars.count, CharacterSet.whitespacesAndNewlines.contains(scalars[i]) { i += 1 }
            var value = ""
            if i < scalars.count, scalars[i] == "=" {
                i += 1
                while i < scalars.count, CharacterSet.whitespacesAndNewlines.contains(scalars[i]) { i += 1 }
                if i < scalars.count, scalars[i] == "\"" || scalars[i] == "'" {
                    let q = scalars[i]; i += 1
                    while i < scalars.count, scalars[i] != q { value.unicodeScalars.append(scalars[i]); i += 1 }
                    i += 1
                } else {
                    while i < scalars.count, !CharacterSet.whitespacesAndNewlines.contains(scalars[i]) { value.unicodeScalars.append(scalars[i]); i += 1 }
                }
            }
            if !key.isEmpty { attributes[key.lowercased()] = decodeEntities(value) }
        }
        return (name.lowercased(), attributes)
    }

    static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}", "shy": "\u{00AD}",
        "ndash": "–", "mdash": "—", "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”",
        "laquo": "«", "raquo": "»", "bdquo": "„", "copy": "©", "reg": "®", "trade": "™", "euro": "€", "deg": "°",
        "auml": "ä", "ouml": "ö", "uuml": "ü", "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü", "szlig": "ß", "eacute": "é",
        "egrave": "è", "agrave": "à", "middot": "·", "bull": "•", "times": "×", "sect": "§",
    ]

    public static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        var i = s.startIndex
        while i < s.endIndex {
            if s[i] == "&", let semi = s[i...].prefix(12).firstIndex(of: ";") {
                let name = String(s[s.index(after: i)..<semi])
                var replacement: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    replacement = UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String($0) }
                } else if name.hasPrefix("#") {
                    replacement = UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map { String($0) }
                } else {
                    replacement = namedEntities[name]
                }
                if let replacement {
                    out += replacement
                    i = s.index(after: semi)
                    continue
                }
            }
            out.append(s[i])
            i = s.index(after: i)
        }
        return out
    }

    // MARK: Parser

    public static func parse(_ html: String) -> [RichBlock] {
        var parser = TreeBuilder(tokens: tokenize(html))
        return parser.blocks()
    }

    struct TreeBuilder {
        let tokens: [Token]
        var index = 0

        init(tokens: [Token]) { self.tokens = tokens }

        static let blockElements: Set<String> = ["p", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "blockquote", "pre",
                                                 "table", "thead", "tbody", "tfoot", "tr", "td", "th", "figure", "figcaption",
                                                 "div", "section", "article", "aside", "header", "footer", "nav", "main", "dl", "dt", "dd"]

        /// Blocks until the close tag `until` (or the end).
        mutating func blocks(until: String? = nil) -> [RichBlock] {
            var result: [RichBlock] = []
            var pending: [RichInline] = []
            func flushParagraph() {
                let cleaned = TreeBuilder.normalize(pending)
                if !cleaned.isEmpty { result.append(.paragraph(cleaned)) }
                pending = []
            }
            while index < tokens.count {
                let token = tokens[index]
                switch token {
                case .close(let name):
                    if name == until { index += 1; flushParagraph(); return result }
                    if TreeBuilder.blockElements.contains(name) {
                        // a stray close of an outer block ends this one too
                        if until != nil && name != "p" { flushParagraph(); return result }
                    }
                    index += 1
                case .text, .open("a", _), .open("strong", _), .open("b", _), .open("em", _), .open("i", _), .open("u", _),
                     .open("s", _), .open("del", _), .open("strike", _), .open("code", _), .open("span", _), .open("sup", _),
                     .open("sub", _), .open("small", _), .open("mark", _), .open("abbr", _), .open("cite", _), .open("q", _),
                     .open("font", _), .open("label", _), .open("time", _):
                    pending += inlines(stopAtBlock: true)
                case .selfClosing("br", _):
                    pending.append(RichInline("\n"))
                    index += 1
                case .selfClosing("hr", _):
                    flushParagraph(); result.append(.rule); index += 1
                case .selfClosing("img", let attributes):
                    flushParagraph()
                    if let src = attributes["src"], !src.isEmpty { result.append(.image(src: src, alt: attributes["alt"], caption: nil)) }
                    index += 1
                case .selfClosing:
                    index += 1
                case .open(let name, _):
                    index += 1
                    switch name {
                    case "p":
                        flushParagraph()
                        let inner = blocks(until: "p")
                        result += inner
                    case "h1", "h2", "h3", "h4", "h5", "h6":
                        flushParagraph()
                        let level = Int(String(name.dropFirst())) ?? 2
                        let inner = inlinesUntil(name)
                        if !inner.isEmpty { result.append(.heading(level: level, inner)) }
                    case "ul", "ol":
                        flushParagraph()
                        result.append(.list(ordered: name == "ol", items: listItems(until: name)))
                    case "blockquote":
                        flushParagraph()
                        let inner = blocks(until: "blockquote")
                        if !inner.isEmpty { result.append(.quote(inner)) }
                    case "pre":
                        flushParagraph()
                        result.append(.code(rawText(until: "pre")))
                    case "table":
                        flushParagraph()
                        if let table = table() { result.append(table) }
                    case "figure":
                        flushParagraph()
                        result += figure()
                    default:
                        // div, section ... are transparent; their content joins this level
                        flushParagraph()
                        result += blocks(until: name)
                    }
                }
            }
            flushParagraph()
            return result
        }

        mutating func listItems(until listName: String) -> [[RichBlock]] {
            var items: [[RichBlock]] = []
            while index < tokens.count {
                switch tokens[index] {
                case .close(let name) where name == listName:
                    index += 1
                    return items
                case .open("li", _):
                    index += 1
                    let item = blocks(until: "li")
                    if !item.isEmpty { items.append(item) }
                case .text(let t) where t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                    index += 1
                default:
                    // content outside li: keep it as an item rather than lose it
                    let item = blocks(until: "li")
                    if !item.isEmpty { items.append(item) }
                    if index < tokens.count, case .close(let name) = tokens[index], name == listName { index += 1; return items }
                }
            }
            return items
        }

        mutating func figure() -> [RichBlock] {
            var image: (String, String?)?
            var caption: [RichInline]?
            var others: [RichBlock] = []
            while index < tokens.count {
                switch tokens[index] {
                case .close("figure"):
                    index += 1
                    if let image { others.insert(.image(src: image.0, alt: image.1, caption: caption), at: 0) }
                    return others
                case .selfClosing("img", let a):
                    if image == nil, let src = a["src"], !src.isEmpty { image = (src, a["alt"]) }
                    index += 1
                case .open("figcaption", _):
                    index += 1
                    caption = inlinesUntil("figcaption")
                case .text(let t) where t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                    index += 1
                default:
                    let inner = blocks(until: "figure")
                    others += inner.filter { if case .image(let src, let alt, _) = $0, image == nil { image = (src, alt); return false }; return true }
                    if let image { others.insert(.image(src: image.0, alt: image.1, caption: caption), at: 0) }
                    return others
                }
            }
            if let image { others.insert(.image(src: image.0, alt: image.1, caption: caption), at: 0) }
            return others
        }

        mutating func table() -> RichBlock? {
            var rows: [[[RichInline]]] = []
            var headerRows = 0
            var inHead = false
            var current: [[RichInline]]?
            var rowIsHeader = true
            while index < tokens.count {
                let token = tokens[index]
                index += 1
                switch token {
                case .close("table"):
                    if let row = current { rows.append(row) }
                    return rows.isEmpty ? nil : .table(rows: rows, headerRows: headerRows)
                case .open("thead", _): inHead = true
                case .close("thead"): inHead = false
                case .open("tr", _):
                    if let row = current { rows.append(row) }
                    current = []
                    rowIsHeader = true
                case .close("tr"):
                    if let row = current {
                        if (inHead || (rowIsHeader && rows.count == headerRows)) && !row.isEmpty { headerRows += 1 }
                        rows.append(row)
                    }
                    current = nil
                case .open("td", _), .open("th", _):
                    if case .open("td", _) = token { rowIsHeader = false }
                    let name: String = { if case .open(let n, _) = token { return n }; return "td" }()
                    if current == nil { current = [] }
                    current?.append(inlinesUntil(name))
                default:
                    break
                }
            }
            if let row = current { rows.append(row) }
            return rows.isEmpty ? nil : .table(rows: rows, headerRows: headerRows)
        }

        mutating func rawText(until name: String) -> String {
            var out = ""
            while index < tokens.count {
                let token = tokens[index]
                index += 1
                switch token {
                case .text(let t): out += t
                case .selfClosing("br", _): out += "\n"
                case .close(let n) where n == name: return out
                default: break
                }
            }
            return out
        }

        /// Inline content until the close tag `name`.
        mutating func inlinesUntil(_ name: String) -> [RichInline] {
            var result: [RichInline] = []
            while index < tokens.count {
                if case .close(let n) = tokens[index], n == name { index += 1; break }
                if case .open(let n, _) = tokens[index], TreeBuilder.blockElements.contains(n), n != name {
                    // block inside an inline context (p inside td): read its text
                    index += 1
                    continue
                }
                if case .close(let n) = tokens[index], TreeBuilder.blockElements.contains(n) { index += 1; continue }
                let before = index
                result += inlines(stopAtBlock: false, stopAt: name)
                if index == before { index += 1 }
            }
            return TreeBuilder.normalize(result)
        }

        /// A run of inline content with styles, up to the next block element.
        mutating func inlines(stopAtBlock: Bool, stopAt: String? = nil) -> [RichInline] {
            var result: [RichInline] = []
            var styles: [(String, RichInline.Style, String?)] = []
            func current() -> (RichInline.Style, String?) {
                var style: RichInline.Style = []
                var link: String?
                for s in styles { style.formUnion(s.1); if let l = s.2 { link = l } }
                return (style, link)
            }
            while index < tokens.count {
                let token = tokens[index]
                switch token {
                case .text(let t):
                    let (style, link) = current()
                    result.append(RichInline(t, style: style, link: link))
                    index += 1
                case .selfClosing("br", _):
                    result.append(RichInline("\n"))
                    index += 1
                case .selfClosing("img", _), .selfClosing("hr", _):
                    if stopAtBlock { return result }
                    index += 1
                case .selfClosing:
                    index += 1
                case .open(let name, let attributes):
                    if TreeBuilder.blockElements.contains(name) { return result }
                    var style: RichInline.Style = []
                    var link: String?
                    switch name {
                    case "strong", "b": style = .bold
                    case "em", "i", "cite": style = .italic
                    case "u": style = .underline
                    case "s", "del", "strike": style = .strike
                    case "code", "kbd", "samp": style = .code
                    case "sup": style = .superscript
                    case "sub": style = .subscript
                    case "a": link = attributes["href"]
                    default: break
                    }
                    styles.append((name, style, link))
                    index += 1
                case .close(let name):
                    if let stopAt, name == stopAt, !styles.contains(where: { $0.0 == name }) { return result }
                    if let i = styles.lastIndex(where: { $0.0 == name }) {
                        styles.removeSubrange(i...)
                        index += 1
                    } else if TreeBuilder.blockElements.contains(name) {
                        return result
                    } else {
                        index += 1
                    }
                }
            }
            return result
        }

        /// Collapses HTML whitespace, merges runs of the same style, trims the ends.
        static func normalize(_ inlines: [RichInline]) -> [RichInline] {
            var merged: [RichInline] = []
            for var item in inlines {
                if item.text == "\n" {
                    merged.append(item)
                    continue
                }
                item.text = collapse(item.text)
                if item.text.isEmpty { continue }
                if var last = merged.last, last.style == item.style, last.link == item.link, last.text != "\n" {
                    if last.text.hasSuffix(" ") && item.text.hasPrefix(" ") { item.text.removeFirst() }
                    last.text += item.text
                    merged[merged.count - 1] = last
                } else {
                    if let last = merged.last, last.text.hasSuffix(" ") || last.text == "\n", item.text.hasPrefix(" ") { item.text.removeFirst() }
                    if !item.text.isEmpty { merged.append(item) }
                }
            }
            // trim
            while let first = merged.first, first.text == "\n" || first.text.trimmingCharacters(in: .whitespaces).isEmpty { merged.removeFirst() }
            while let last = merged.last, last.text == "\n" || last.text.trimmingCharacters(in: .whitespaces).isEmpty { merged.removeLast() }
            if !merged.isEmpty {
                merged[0].text = String(merged[0].text.drop { $0 == " " })
                var lastText = merged[merged.count - 1].text
                while lastText.hasSuffix(" ") { lastText.removeLast() }
                merged[merged.count - 1].text = lastText
            }
            return merged
        }

        static func collapse(_ s: String) -> String {
            var out = ""
            var lastWasSpace = false
            for ch in s {
                if ch == " " || ch == "\n" || ch == "\t" || ch == "\r" {
                    if !lastWasSpace { out.append(" ") }
                    lastWasSpace = true
                } else {
                    out.append(ch)
                    lastWasSpace = false
                }
            }
            return out
        }
    }
}

public extension Array where Element == RichInline {
    var plainText: String { map(\.text).joined() }
}
