// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

/// The native rich text renderer of spec section 10: blocks of RichTextParser as SwiftUI text, lists, quotes, code,
/// tables (scrolling sideways) and images. All text uses text styles, so it follows Dynamic Type.
public struct RichTextView: View {
    let blocks: [RichBlock]
    /// Resolves relative links and image sources (`/var/...`) against the site.
    let site: SiteDescriptor?
    @Environment(\.brand) private var brand

    public init(blocks: [RichBlock], site: SiteDescriptor?) {
        self.blocks = blocks
        self.site = site
    }

    public init(html: String, site: SiteDescriptor?) {
        self.init(blocks: RichTextParser.parse(html), site: site)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.lg) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                BlockView(block: block, site: site)
            }
        }
        .tint(brand.accent)
    }
}

private struct BlockView: View {
    let block: RichBlock
    let site: SiteDescriptor?

    var body: some View {
        switch block {
        case .paragraph(let inlines):
            Text(InlineText.attributed(inlines, site: site))
                .font(.body)
                .lineSpacing(5)
                .foregroundStyle(Tokens.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        case .heading(let level, let inlines):
            Text(InlineText.attributed(inlines, site: site))
                .font(Self.font(forHeading: level))
                .foregroundStyle(Tokens.textPrimary)
                .padding(.top, Tokens.Space.sm)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(Self.accessibilityLevel(level))
                .frame(maxWidth: .infinity, alignment: .leading)
        case .list(let ordered, let items):
            VStack(alignment: .leading, spacing: Tokens.Space.sm) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.sm) {
                        Text(ordered ? "\(index + 1)." : "•")
                            .font(.body.monospacedDigit())
                            .foregroundStyle(Tokens.textSecondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Tokens.Space.sm) {
                            ForEach(Array(item.enumerated()), id: \.offset) { _, child in
                                BlockView(block: child, site: site)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        case .quote(let inner):
            HStack(alignment: .top, spacing: Tokens.Space.md) {
                RoundedRectangle(cornerRadius: 2).fill(Tokens.border).frame(width: 4)
                VStack(alignment: .leading, spacing: Tokens.Space.sm) {
                    ForEach(Array(inner.enumerated()), id: \.offset) { _, child in
                        BlockView(block: child, site: site).italic()
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        case .code(let code):
            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .padding(Tokens.Space.md)
            }
            .background(Tokens.surfaceSunken, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm))
        case .image(let src, let alt, let caption):
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                RemoteImage(url: site?.webURL(for: src) ?? URL(string: src), alt: alt, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
                if let caption, !caption.isEmpty {
                    Text(InlineText.attributed(caption, site: site))
                        .font(.footnote)
                        .foregroundStyle(Tokens.textSecondary)
                }
            }
        case .table(let rows, let headerRows):
            ScrollView(.horizontal, showsIndicators: true) {
                Grid(alignment: .leading, horizontalSpacing: Tokens.Space.lg, verticalSpacing: Tokens.Space.sm) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(InlineText.attributed(cell, site: site))
                                    .font(rowIndex < headerRows ? .subheadline.weight(.semibold) : .subheadline)
                                    .foregroundStyle(Tokens.textPrimary)
                            }
                        }
                        if rowIndex < rows.count - 1 { Divider() }
                    }
                }
                .padding(Tokens.Space.md)
            }
            .background(Tokens.surface, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm))
        case .rule:
            Divider()
        }
    }

    static func font(forHeading level: Int) -> Font {
        switch level {
        case 1: return .title.weight(.bold)
        case 2: return .title2.weight(.semibold)
        case 3: return .title3.weight(.semibold)
        default: return .headline
        }
    }

    static func accessibilityLevel(_ level: Int) -> AccessibilityHeadingLevel {
        switch level {
        case 1: return .h1
        case 2: return .h2
        case 3: return .h3
        case 4: return .h4
        case 5: return .h5
        default: return .h6
        }
    }
}

enum InlineText {
    static func attributed(_ inlines: [RichInline], site: SiteDescriptor?) -> AttributedString {
        var result = AttributedString()
        for inline in inlines {
            var part = AttributedString(inline.text)
            var intent: InlinePresentationIntent = []
            if inline.style.contains(.bold) { intent.insert(.stronglyEmphasized) }
            if inline.style.contains(.italic) { intent.insert(.emphasized) }
            if inline.style.contains(.code) { intent.insert(.code) }
            if inline.style.contains(.strike) { intent.insert(.strikethrough) }
            if !intent.isEmpty { part.inlinePresentationIntent = intent }
            if inline.style.contains(.underline) { part.swiftUI.underlineStyle = .single }
            if inline.style.contains(.superscript) { part.swiftUI.baselineOffset = 6 }
            if inline.style.contains(.subscript) { part.swiftUI.baselineOffset = -4 }
            if let link = inline.link, !link.hasPrefix("#"), let url = site?.webURL(for: link) ?? URL(string: link) {
                part.link = url
            }
            result += part
        }
        return result
    }
}
#endif
