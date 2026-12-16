// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import MapKit
import ExpCore

/// One field of R3 through its renderer (spec section 4, R3).
struct FieldView: View {
    let identifier: String
    let name: String
    let value: FieldValue
    let site: SiteDescriptor
    let imageAlias: String
    let open: (ReaderDestination) -> Void
    let onImage: (URL) -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.brand) private var brand

    init(identifier: String, name: String, value: FieldValue, site: SiteDescriptor, imageAlias: String,
         open: @escaping (ReaderDestination) -> Void, onImage: @escaping (URL) -> Void) {
        self.identifier = identifier
        self.name = name
        self.value = value
        self.site = site
        self.imageAlias = imageAlias
        self.open = open
        self.onImage = onImage
    }

    /// Body text and images speak for themselves; small values get their field name as a label.
    private var showsLabel: Bool {
        switch value {
        case .richText, .image: return false
        default: return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
            if showsLabel {
                Text(name)
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(Tokens.textSecondary)
                    .accessibilityHidden(true)
            }
            rendered
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: showsLabel ? .combine : .contain)
        .accessibilityIdentifier("field.\(identifier)")
    }

    @ViewBuilder
    private var rendered: some View {
        switch value {
        case .text(let text):
            Text(text).font(.body).foregroundStyle(Tokens.textPrimary).textSelection(.enabled)
        case .richText(let html, _):
            RichTextView(html: html, site: site)
        case .image(let image):
            Button { onImage(image.url(alias: imageAlias)) } label: {
                RemoteImage(url: image.url(alias: imageAlias), alt: image.alt, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(image.width.flatMap { w in image.height.map { h in CGFloat(w) / CGFloat(max(h, 1)) } } ?? 16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.md, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint(L10n.t("content_image_zoom_hint"))
        case .relations(let refs):
            VStack(alignment: .leading, spacing: Tokens.Space.sm) {
                ForEach(refs) { ref in
                    Button {
                        if let location = ref.mainLocationID { open(.location(location)) } else { open(.content(ref.id)) }
                    } label: {
                        HStack {
                            Image(systemName: "doc.text").foregroundStyle(brand.accent).accessibilityHidden(true)
                            Text(ref.name).foregroundStyle(Tokens.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(Tokens.textSecondary).accessibilityHidden(true)
                        }
                        .padding(Tokens.Space.md)
                        .frame(minHeight: Tokens.Size.touchTarget)
                        .cardBackground()
                    }
                    .buttonStyle(.plain)
                }
            }
        case .link(let url, let label):
            Link(destination: url) {
                Label(label ?? url.host ?? url.absoluteString, systemImage: "link")
            }
            .tint(brand.accent)
        case .boolean(let flag):
            Label(flag ? L10n.t("common_yes") : L10n.t("common_no"), systemImage: flag ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(flag ? Tokens.success : Tokens.textSecondary)
        case .number(let number):
            Text(number, format: .number).font(.body.monospacedDigit())
        case .date(let date):
            Text(date, format: .dateTime.day().month(.wide).year().hour().minute())
        case .tags(let tags):
            FlowLayout(spacing: Tokens.Space.sm) {
                ForEach(tags, id: \.self) { tag in
                    NavigationLink(value: SearchRequest(query: tag)) {
                        Text(tag)
                            .font(.subheadline)
                            .padding(.horizontal, Tokens.Space.md)
                            .padding(.vertical, Tokens.Space.xs)
                            .frame(minHeight: 32)
                            .background(brand.accent.opacity(0.12), in: Capsule())
                            .foregroundStyle(brand.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L10n.t("content_tag_search_hint"))
                }
            }
        case .selection(let options):
            Text(options.joined(separator: ", "))
        case .email(let address):
            if let url = URL(string: "mailto:\(address)") {
                Link(address, destination: url).tint(brand.accent)
            } else {
                Text(address)
            }
        case .location(let latitude, let longitude, let address):
            let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 1500, longitudinalMeters: 1500)),
                    interactionModes: []) {
                    Marker(address ?? name, coordinate: coordinate)
                }
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.md, style: .continuous))
                .accessibilityLabel(address ?? name)
                Button {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
                    item.name = address ?? name
                    item.openInMaps()
                } label: {
                    Label(L10n.t("content_open_maps_action"), systemImage: "map")
                }
                .tint(brand.accent)
            }
        case .other(let text):
            Text(text).font(.callout).foregroundStyle(Tokens.textSecondary).textSelection(.enabled)
        }
    }
}

/// A search started from a tag chip.
public struct SearchRequest: Hashable {
    public let query: String
}

/// Lays chips out in rows, wrapping as the width needs.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

public struct GalleryImage: Identifiable, Hashable {
    public let url: URL
    public let alt: String?
    public var id: URL { url }
}

/// All images of an object, swipe through, pinch and double tap to zoom (spec R3).
struct ImageGallery: View {
    let images: [GalleryImage]
    @State var selection: URL
    @Environment(\.dismiss) private var dismiss

    init(images: [GalleryImage], start: URL) {
        self.images = images.isEmpty ? [GalleryImage(url: start, alt: nil)] : images
        _selection = State(initialValue: start)
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $selection) {
                ForEach(images) { image in
                    ZoomableImage(image: image).tag(image.url)
                }
            }
            #if os(iOS)
            .tabViewStyle(.page(indexDisplayMode: images.count > 1 ? .automatic : .never))
            #endif
            .background(Color.black)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common_close_button")) { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 480)
        #endif
    }
}

struct ZoomableImage: View {
    let image: GalleryImage
    @State private var scale: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        RemoteImage(url: image.url, alt: image.alt, contentMode: .fit)
            .scaleEffect(scale * pinch)
            .gesture(MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { value in scale = min(max(scale * value.magnification, 1), 5) })
            .onTapGesture(count: 2) { withAnimation(.easeOut(duration: Tokens.Motion.micro)) { scale = scale > 1 ? 1 : 2.5 } }
            .accessibilityZoomAction { action in
                scale = action.direction == .zoomIn ? min(scale + 0.5, 5) : max(scale - 0.5, 1)
            }
    }
}
#endif
