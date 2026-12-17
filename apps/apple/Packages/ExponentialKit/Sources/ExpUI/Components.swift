// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

/// An image of the site, with a quiet placeholder while it loads and when it fails. Decorative images (no alt text
/// known and `decorative` set) are hidden from VoiceOver (spec section 12).
public struct RemoteImage: View {
    let url: URL?
    let alt: String?
    let decorative: Bool
    var contentMode: ContentMode = .fill

    public init(url: URL?, alt: String?, decorative: Bool = false, contentMode: ContentMode = .fill) {
        self.url = url
        self.alt = alt
        self.decorative = decorative
        self.contentMode = contentMode
    }

    public var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: Tokens.Motion.micro))) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: contentMode)
            case .failure:
                placeholder(systemImage: "photo")
            default:
                placeholder(systemImage: nil)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(alt ?? "")
        .accessibilityAddTraits(.isImage)
        .accessibilityHidden(decorative || (alt ?? "").isEmpty)
    }

    private func placeholder(systemImage: String?) -> some View {
        ZStack {
            Tokens.surfaceSunken
            if let systemImage {
                Image(systemName: systemImage).font(.title3).foregroundStyle(Tokens.textSecondary)
            }
        }
    }
}

/// "Offline – showing saved content" and the "Updated …" stamp of spec section 8.
public struct FreshnessBanner: View {
    let origin: FetchOrigin
    let fetchedAt: Date

    public init(origin: FetchOrigin, fetchedAt: Date) {
        self.origin = origin
        self.fetchedAt = fetchedAt
    }

    public var body: some View {
        if origin == .offline {
            Label(L10n.t("common_offline_banner"), systemImage: "wifi.slash")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Tokens.warning)
                .padding(.horizontal, Tokens.Space.md)
                .padding(.vertical, Tokens.Space.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Tokens.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: Tokens.Radius.sm))
                .accessibilityAddTraits(.isStaticText)
        } else if Date().timeIntervalSince(fetchedAt) > 300 {
            Text(L10n.t("common_updated_stamp", fetchedAt.formatted(.relative(presentation: .named))))
                .font(.caption)
                .foregroundStyle(Tokens.textSecondary)
        }
    }
}

/// The empty and error states of every screen: a symbol, a title, a line, an optional action.
public struct StateView: View {
    let systemImage: String
    let title: String
    let message: String?
    let actionTitle: String?
    let action: (() -> Void)?

    public init(systemImage: String, title: String, message: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public init(error: AppError, retry: (() -> Void)?) {
        let symbol: String
        switch error {
        case .offline: symbol = "wifi.slash"
        case .forbidden, .unauthorized: symbol = "lock"
        case .notFound: symbol = "questionmark.folder"
        case .disabled: symbol = "power"
        case .rateLimited: symbol = "hourglass"
        default: symbol = "exclamationmark.triangle"
        }
        self.init(systemImage: symbol, title: L10n.t("error_title"), message: L10n.message(for: error),
                  actionTitle: error.isRetryable && retry != nil ? L10n.t("common_retry_button") : nil, action: retry)
    }

    public var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message { Text(message).textSelection(.enabled) }
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

/// A row of a content list (R1, R2, R4): thumbnail, name, class, date; a chevron comes from the list itself.
public struct ContentRow: View {
    let item: ContentItem
    let thumbnailAlias: String
    let showHidden: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(item: ContentItem, thumbnailAlias: String, showHidden: Bool = false) {
        self.item = item
        self.thumbnailAlias = thumbnailAlias
        self.showHidden = showHidden
    }

    private var thumbnail: FieldValue.ImageValue? {
        ContentPresentation.firstImage(of: item)
    }

    public var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Space.sm))
                                                  : AnyLayout(HStackLayout(alignment: .center, spacing: Tokens.Space.md))
        layout {
            if let thumbnail {
                RemoteImage(url: thumbnail.url(alias: thumbnailAlias), alt: thumbnail.alt, decorative: true)
                    .frame(width: Tokens.Size.thumbnail, height: Tokens.Size.thumbnail)
                    .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
            }
            VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                Text(item.name)
                    .font(.headline)
                    .foregroundStyle(Tokens.textPrimary)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                HStack(spacing: Tokens.Space.xs) {
                    Text(item.className)
                    Text(verbatim: "·").accessibilityHidden(true)
                    Text(item.modifiedDate, format: .dateTime.day().month(.abbreviated).year())
                    if showHidden && (item.isHidden || item.isInvisible) {
                        Label(L10n.t("content_hidden_badge"), systemImage: "eye.slash")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(Tokens.warning)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Tokens.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Tokens.Space.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A card of the home screen (R1): image on top, name, class, date.
public struct ContentCard: View {
    let item: ContentItem
    let imageAlias: String

    public init(item: ContentItem, imageAlias: String) {
        self.item = item
        self.imageAlias = imageAlias
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let image = ContentPresentation.firstImage(of: item) {
                RemoteImage(url: image.url(alias: imageAlias), alt: image.alt, decorative: true)
                    .frame(height: 150)
                    .frame(maxWidth: .infinity)
                    .clipped()
            }
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                Text(item.className.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(Tokens.textSecondary)
                Text(item.name)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Tokens.textPrimary)
                    .multilineTextAlignment(.leading)
                if let summary = ContentPresentation.summary(of: item) {
                    Text(summary)
                        .font(.callout)
                        .foregroundStyle(Tokens.textSecondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                Text(item.publishedDate, format: .dateTime.day().month(.wide).year())
                    .font(.footnote)
                    .foregroundStyle(Tokens.textSecondary)
            }
            .padding(Tokens.Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .cardBackground()
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.md, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// What lists and cards show of an item, from its fields.
public enum ContentPresentation {
    static let imageFields = ["image", "teaser_image", "main_image", "picture", "photo", "cover"]
    static let summaryFields = ["teaser_intro", "intro", "full_intro", "short_description", "description", "summary", "lead", "body"]

    public static func firstImage(of item: ContentItem) -> FieldValue.ImageValue? {
        for key in imageFields {
            if let value = item.fieldMap[key], case .image(let image)? = FieldInterpreter.interpret(value) { return image }
        }
        for key in item.fieldMap.keys.sorted() {
            if case .image(let image)? = FieldInterpreter.interpret(item.fieldMap[key]!) { return image }
        }
        return nil
    }

    public static func summary(of item: ContentItem) -> String? {
        for key in summaryFields {
            guard let value = item.fieldMap[key], let interpreted = FieldInterpreter.interpret(value) else { continue }
            switch interpreted {
            case .richText(_, let text):
                let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { return String(t.prefix(220)) }
            case .text(let t):
                return String(t.prefix(220))
            default:
                continue
            }
        }
        return nil
    }

    /// The fields of R3 in class order: the class contract when readable, else the order of the answer.
    public static func orderedFields(of item: ContentItem, body: Data?, contentClass: ContentClass?) -> [(identifier: String, name: String, value: FieldValue)] {
        var order: [(String, String, String?)] = []
        if let contentClass {
            order = contentClass.fields.map { ($0.identifier, $0.name, $0.datatype) }
        } else {
            let keys = body.map(JSONFieldOrder.fieldKeys(in:)) ?? []
            let known = keys.isEmpty ? item.fieldMap.keys.sorted() : keys
            order = known.map { ($0, FieldInterpreter.humanize($0), nil) }
        }
        let titleKeys: Set<String> = ["title", "name", "headline", "short_name", "short_title"]
        return order.compactMap { identifier, name, datatype in
            // eztags: the structured <field>_tags of 6.0.15 wins over the raw string; the _tags key itself is not a field
            if identifier.hasSuffix("_tags"), item.fieldMap[String(identifier.dropLast(5))] != nil { return nil }
            guard !readerHiddenFieldIdentifiers.contains(identifier),
                  let raw = item.fieldMap[identifier + "_tags"].flatMap({ $0.arrayValue == nil ? nil : $0 }) ?? item.fieldMap[identifier],
                  let value = FieldInterpreter.interpret(raw, datatype: item.fieldMap[identifier + "_tags"]?.arrayValue == nil ? datatype : nil)
            else { return nil }
            // the title is the screen's title already
            if titleKeys.contains(identifier), case .text(let t) = value, t == item.name { return nil }
            return (identifier, name, value)
        }
    }
}
#endif
