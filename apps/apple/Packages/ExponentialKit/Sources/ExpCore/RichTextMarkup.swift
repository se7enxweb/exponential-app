// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// The plain-text form the rich text editor works on (spec section 9, ezxmltext: paragraphs, H2–H4, bold, italic,
/// link, bulleted and numbered lists, quote), and its conversion to the simple HTML the kernel takes
/// (`format: HTML`) and back from the stored HTML.
///
///     ## Heading            ### Heading 3          #### Heading 4
///     **bold**  *italic*  [text](https://link)
///     - item                1. item                > quote
///
/// Paragraphs are separated by an empty line. Anything else is text, escaped.
public enum RichTextMarkup {
    // MARK: HTML -> markup

    public static func markup(fromHTML html: String) -> String {
        markup(from: RichTextParser.parse(html))
    }

    public static func markup(from blocks: [RichBlock]) -> String {
        blocks.compactMap(block).joined(separator: "\n\n")
    }

    private static func block(_ block: RichBlock) -> String? {
        switch block {
        case .paragraph(let inlines): return inline(inlines)
        case .heading(let level, let inlines): return String(repeating: "#", count: min(max(level, 2), 4)) + " " + inline(inlines)
        case .list(let ordered, let items):
            return items.enumerated().map { index, item in
                let text = item.compactMap { b -> String? in
                    if case .paragraph(let i) = b { return inline(i) }
                    return Self.block(b)
                }.joined(separator: " ")
                return (ordered ? "\(index + 1). " : "- ") + text
            }.joined(separator: "\n")
        case .quote(let inner): return inner.compactMap(Self.block).map { "> " + $0 }.joined(separator: "\n>\n")
        case .code(let code): return code
        case .image, .rule: return nil
        case .table(let rows, _): return rows.map { $0.map(inline).joined(separator: " | ") }.joined(separator: "\n")
        }
    }

    private static func inline(_ inlines: [RichInline]) -> String {
        inlines.map { item in
            var t = item.text == "\n" ? "\n" : item.text
            if item.style.contains(.italic) { t = "*\(t)*" }
            if item.style.contains(.bold) { t = "**\(t)**" }
            if let link = item.link { t = "[\(t)](\(link))" }
            return t
        }.joined()
    }

    // MARK: markup -> HTML

    public static func html(fromMarkup markup: String) -> String {
        var out: [String] = []
        let blocks = markup.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
        for raw in blocks {
            let lines = raw.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard !lines.isEmpty else { continue }
            if lines.allSatisfy({ $0.hasPrefix("- ") || $0.hasPrefix("* ") }) {
                out.append("<ul>" + lines.map { "<li>" + inlineHTML(String($0.dropFirst(2))) + "</li>" }.joined() + "</ul>")
            } else if lines.allSatisfy({ orderedItem($0) != nil }) {
                out.append("<ol>" + lines.map { "<li>" + inlineHTML(orderedItem($0)!) + "</li>" }.joined() + "</ol>")
            } else if lines.allSatisfy({ $0.hasPrefix(">") }) {
                let text = lines.map { $0.dropFirst().trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                out.append("<blockquote><p>" + text.map(inlineHTML).joined(separator: "<br/>") + "</p></blockquote>")
            } else if lines.count == 1, let (level, text) = heading(lines[0]) {
                out.append("<h\(level)>" + inlineHTML(text) + "</h\(level)>")
            } else {
                out.append("<p>" + lines.map(inlineHTML).joined(separator: "<br/>") + "</p>")
            }
        }
        return out.joined(separator: "\n")
    }

    static func heading(_ line: String) -> (Int, String)? {
        for level in [4, 3, 2] {
            let prefix = String(repeating: "#", count: level) + " "
            if line.hasPrefix(prefix) { return (level, String(line.dropFirst(prefix.count))) }
        }
        if line.hasPrefix("# ") { return (2, String(line.dropFirst(2))) }
        return nil
    }

    static func orderedItem(_ line: String) -> String? {
        let digits = line.prefix { $0.isNumber }
        guard !digits.isEmpty, line.dropFirst(digits.count).hasPrefix(". ") else { return nil }
        return String(line.dropFirst(digits.count + 2))
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// **bold**, *italic*, [text](url) inside a line; the rest escaped.
    static func inlineHTML(_ text: String) -> String {
        var out = ""
        var rest = Substring(text)
        while !rest.isEmpty {
            if rest.hasPrefix("**"), let end = rest.dropFirst(2).range(of: "**") {
                out += "<strong>" + inlineHTML(String(rest[rest.index(rest.startIndex, offsetBy: 2)..<end.lowerBound])) + "</strong>"
                rest = rest[end.upperBound...]
            } else if rest.hasPrefix("*"), let end = rest.dropFirst().firstIndex(of: "*") {
                out += "<em>" + inlineHTML(String(rest[rest.index(after: rest.startIndex)..<end])) + "</em>"
                rest = rest[rest.index(after: end)...]
            } else if rest.hasPrefix("["), let close = rest.range(of: "]("), let end = rest[close.upperBound...].firstIndex(of: ")") {
                let label = String(rest[rest.index(after: rest.startIndex)..<close.lowerBound])
                let url = String(rest[close.upperBound..<end]).trimmingCharacters(in: .whitespaces)
                let lower = url.lowercased()
                if lower.hasPrefix("javascript:") || lower.hasPrefix("data:") || lower.hasPrefix("vbscript:") {
                    out += escape(label)
                } else {
                    out += "<a href=\"\(escape(url))\">" + inlineHTML(label) + "</a>"
                }
                rest = rest[rest.index(after: end)...]
            } else {
                out += escape(String(rest.first!))
                rest = rest.dropFirst()
            }
        }
        return out
    }
}
