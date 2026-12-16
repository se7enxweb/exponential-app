// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

/// Where Reader navigates inside a stack.
public enum ReaderDestination: Hashable {
    case location(Int)
    case path(String)
    case content(Int)
}

/// The state of a screen that loads one thing.
enum Loadable<Value> {
    case idle
    case loading
    case loaded(Value)
    case failed(AppError)

    var value: Value? {
        if case .loaded(let v) = self { return v }
        return nil
    }
}

// MARK: - R1 Home

public struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.brand) private var brand
    let services: SiteServices
    @State private var root: Loadable<Fetched<ContentItem>> = .idle
    @State private var children: [ContentItem] = []

    public init(services: SiteServices) {
        self.services = services
    }

    public var body: some View {
        Group {
            switch root {
            case .idle, .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let error):
                StateView(error: error) { Task { await load() } }
            case .loaded(let fetched):
                content(fetched)
            }
        }
        .navigationTitle(services.site.name)
        .task(id: services.site.id) { await load() }
        .refreshable { await load() }
    }

    private func content(_ fetched: Fetched<ContentItem>) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.xl) {
                FreshnessBanner(origin: fetched.origin, fetchedAt: fetched.fetchedAt)
                if let hero = ContentPresentation.firstImage(of: fetched.value) {
                    RemoteImage(url: hero.url(alias: model.config.media.imageAlias), alt: hero.alt)
                        .frame(height: 220)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous))
                }
                if let summary = ContentPresentation.summary(of: fetched.value) {
                    Text(summary).font(.title3).foregroundStyle(Tokens.textSecondary)
                }
                if children.isEmpty {
                    StateView(systemImage: "tray", title: L10n.t("home_empty_title"))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: Tokens.Space.lg, alignment: .top)],
                              spacing: Tokens.Space.lg) {
                        ForEach(children, id: \.location.id) { item in
                            NavigationLink(value: ReaderDestination.location(item.location.id)) {
                                ContentCard(item: item, imageAlias: model.config.media.imageAlias)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("home.card.\(item.location.id)")
                        }
                    }
                }
            }
            .padding(Tokens.Space.lg)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .background(Tokens.background)
    }

    private func load() async {
        if root.value == nil { root = .loading }
        do {
            let fetched = try await services.reader.resolve(path: "/")
            let page = try await services.reader.children(of: fetched.value.location.id, offset: 0, limit: 25, sort: nil, order: nil)
            children = page.value.items
            root = .loaded(fetched)
        } catch {
            if root.value == nil { root = .failed(AppError.from(error)) }
            else { model.toast = L10n.message(for: AppError.from(error)) }
        }
    }
}

// MARK: - R2 Browse and the children list

/// Children of a location, 25 at a time, loaded as the list scrolls (spec R2).
@MainActor
@Observable
final class ChildrenLoader {
    var items: [ContentItem] = []
    var total = 0
    var isLoading = false
    var error: AppError?
    var origin: FetchOrigin = .network
    var fetchedAt = Date()
    var sort: SortChoice = .location
    private var offset = 0

    enum SortChoice: String, CaseIterable, Identifiable {
        case location, name, published
        var id: String { rawValue }
        var apiSort: ChildSort? {
            switch self {
            case .location: return nil
            case .name: return .name
            case .published: return .published
            }
        }
        var apiOrder: ChildOrder? {
            switch self {
            case .location: return nil
            case .name: return .asc
            case .published: return .desc
            }
        }
        var title: String { L10n.t("browse_sort_\(rawValue)_option") }
    }

    var hasMore: Bool { items.count < total }

    func reload(reader: ContentReading, location: Int) async {
        offset = 0
        await load(reader: reader, location: location, replace: true)
    }

    func loadMore(reader: ContentReading, location: Int) async {
        guard hasMore, !isLoading else { return }
        await load(reader: reader, location: location, replace: false)
    }

    private func load(reader: ContentReading, location: Int, replace: Bool) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await reader.children(of: location, offset: replace ? 0 : offset, limit: 25, sort: sort.apiSort, order: sort.apiOrder)
            items = replace ? page.value.items : items + page.value.items
            total = page.value.total
            offset = items.count
            origin = page.origin
            fetchedAt = page.fetchedAt
            error = nil
        } catch {
            self.error = AppError.from(error)
        }
    }
}

public struct BrowseView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    let locationID: Int
    @State private var loader = ChildrenLoader()

    public init(services: SiteServices, locationID: Int) {
        self.services = services
        self.locationID = locationID
    }

    public var body: some View {
        List {
            if loader.origin == .offline {
                FreshnessBanner(origin: loader.origin, fetchedAt: loader.fetchedAt).listRowSeparator(.hidden)
            }
            ChildrenSection(loader: loader, services: services, locationID: locationID)
        }
        .listStyle(.plain)
        .overlay {
            if let error = loader.error, loader.items.isEmpty {
                StateView(error: error) { Task { await loader.reload(reader: services.reader, location: locationID) } }
            } else if !loader.isLoading && loader.items.isEmpty && loader.error == nil && loader.total == 0 {
                StateView(systemImage: "tray", title: L10n.t("browse_empty_title"))
            }
        }
        .navigationTitle(L10n.t("browse_title"))
        .toolbar { SortMenu(loader: loader, services: services, locationID: locationID) }
        .task(id: locationID) { await loader.reload(reader: services.reader, location: locationID) }
        .refreshable { await loader.reload(reader: services.reader, location: locationID) }
    }
}

struct SortMenu: ToolbarContent {
    @Bindable var loader: ChildrenLoader
    let services: SiteServices
    let locationID: Int

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Picker(L10n.t("browse_sort_label"), selection: $loader.sort) {
                    ForEach(ChildrenLoader.SortChoice.allCases) { Text($0.title).tag($0) }
                }
            } label: {
                Label(L10n.t("browse_sort_label"), systemImage: "arrow.up.arrow.down")
            }
            .onChange(of: loader.sort) {
                Task { await loader.reload(reader: services.reader, location: locationID) }
            }
        }
    }
}

struct ChildrenSection: View {
    @Environment(AppModel.self) private var model
    let loader: ChildrenLoader
    let services: SiteServices
    let locationID: Int

    var body: some View {
        ForEach(loader.items, id: \.location.id) { item in
            NavigationLink(value: ReaderDestination.location(item.location.id)) {
                ContentRow(item: item, thumbnailAlias: model.config.media.thumbnailAlias,
                           showHidden: model.mode != .reader)
            }
            .accessibilityIdentifier("browse.row.\(item.location.id)")
            .onAppear {
                if item.location.id == loader.items.last?.location.id {
                    Task { await loader.loadMore(reader: services.reader, location: locationID) }
                }
            }
        }
        if loader.isLoading && !loader.items.isEmpty {
            HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
        }
    }
}

// MARK: - R3 Content

public struct ContentDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.brand) private var brand
    @Environment(\.openURL) private var openURL
    let services: SiteServices
    let destination: ReaderDestination
    @State private var item: Loadable<Fetched<ContentItem>> = .idle
    @State private var contentClass: ContentClass?
    @State private var children = ChildrenLoader()
    @State private var isPinned = false
    @State private var breadcrumb: [(id: Int, name: String)] = []
    @State private var pushed: ReaderDestination?
    @State private var galleryStart: URL?
    @State private var editingDraft: UUID?
    @State private var confirmTrash = false
    @State private var moving = false
    @State private var showingTranslations = false
    @State private var showingVersions = false

    public init(services: SiteServices, destination: ReaderDestination) {
        self.services = services
        self.destination = destination
    }

    public var body: some View {
        Group {
            switch item {
            case .idle, .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let error):
                StateView(error: error) { Task { await load() } }
            case .loaded(let fetched):
                detail(fetched)
            }
        }
        .navigationTitle(item.value?.value.name ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: destination) { await load() }
        .refreshable { await load() }
        .navigationDestination(item: $pushed) { next in
            ContentDetailView(services: services, destination: next)
        }
        .navigationDestination(item: $editingDraft) { id in
            ContentEditorView(services: services, draftID: id)
        }
        .environment(\.openURL, OpenURLAction { url in handle(url) })
    }

    @ViewBuilder
    private func detail(_ fetched: Fetched<ContentItem>) -> some View {
        let content = fetched.value
        let fields = ContentPresentation.orderedFields(of: content, body: fetched.body, contentClass: contentClass)
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.xl) {
                FreshnessBanner(origin: fetched.origin, fetchedAt: fetched.fetchedAt)
                if breadcrumb.count > 1 {
                    BreadcrumbView(items: breadcrumb) { id in pushed = .location(id) }
                }
                VStack(alignment: .leading, spacing: Tokens.Space.sm) {
                    Text(content.name)
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Tokens.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("content.title")
                    MetaLine(content: content, translations: model.currentCapabilities?.translations ?? [])
                }
                ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                    FieldView(identifier: field.identifier, name: field.name, value: field.value, site: services.site,
                              imageAlias: model.config.media.imageAlias) { pushed = $0 } onImage: { galleryStart = $0 }
                }
                if !children.items.isEmpty {
                    VStack(alignment: .leading, spacing: Tokens.Space.sm) {
                        Text(L10n.t("content_children_heading"))
                            .font(.title3.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(children.items, id: \.location.id) { child in
                                Button { pushed = .location(child.location.id) } label: {
                                    ContentRow(item: child, thumbnailAlias: model.config.media.thumbnailAlias, showHidden: model.mode != .reader)
                                }
                                .buttonStyle(.plain)
                                .onAppear {
                                    if child.location.id == children.items.last?.location.id {
                                        Task { await children.loadMore(reader: services.reader, location: content.location.id) }
                                    }
                                }
                                Divider()
                            }
                        }
                    }
                }
            }
            .padding(Tokens.Space.lg)
            .readingColumn()
        }
        .background(Tokens.background)
        .toolbar { actions(content) }
        .sheet(item: Binding(get: { galleryStart.map(IdentifiedURL.init) }, set: { galleryStart = $0?.url })) { start in
            ImageGallery(images: ContentDetailView.allImages(content: content, fields: fields, site: services.site, alias: model.config.media.imageAlias),
                         start: start.url)
        }
    }

    @ToolbarContentBuilder
    private func actions(_ content: ContentItem) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if model.canEdit {
                Button {
                    edit(content)
                } label: {
                    Label(L10n.t("content_edit_action"), systemImage: "pencil")
                }
                .accessibilityIdentifier("content.edit")
            }
            if model.config.features.bookmarks {
                Button {
                    model.toggleBookmark(content)
                } label: {
                    Label(model.isBookmarked(content) ? L10n.t("content_bookmark_remove_action") : L10n.t("content_bookmark_action"),
                          systemImage: model.isBookmarked(content) ? "bookmark.fill" : "bookmark")
                }
                .accessibilityIdentifier("content.bookmark")
            }
            if model.config.features.share, let url = services.site.webURL(for: content.url) {
                ShareLink(item: url, subject: Text(content.name)) {
                    Label(L10n.t("content_share_action"), systemImage: "square.and.arrow.up")
                }
            }
            Menu {
                if let url = services.site.webURL(for: content.url) {
                    Button { openURL(url) } label: {
                        Label(L10n.t("content_open_browser_action"), systemImage: "safari")
                    }
                }
                if model.config.features.offline {
                    Button {
                        Task {
                            isPinned.toggle()
                            await services.reader.setPinned(isPinned, location: content.location.id, title: content.name)
                            model.toast = isPinned ? L10n.t("content_saved_offline_toast") : L10n.t("content_removed_offline_toast")
                        }
                    } label: {
                        Label(isPinned ? L10n.t("content_unpin_action") : L10n.t("content_pin_action"),
                              systemImage: isPinned ? "arrow.down.circle.fill" : "arrow.down.circle")
                    }
                }
                if model.canEdit {
                    Divider()
                    if content.location.hidden {
                        Button {
                            Task { await locationAction { try await $0.reveal(nodeID: content.location.id) } }
                        } label: {
                            Label(L10n.t("content_reveal_action"), systemImage: "eye")
                        }
                    } else {
                        Button {
                            Task { await locationAction { try await $0.hide(nodeID: content.location.id) } }
                        } label: {
                            Label(L10n.t("content_hide_action"), systemImage: "eye.slash")
                        }
                    }
                    if model.currentCapabilities?.featureSets.contains("editorial") == true {
                        Button { showingVersions = true } label: {
                            Label(L10n.t("versions_title"), systemImage: "clock.arrow.circlepath")
                        }
                    }
                    Button { showingTranslations = true } label: {
                        Label(L10n.t("translations_title"), systemImage: "character.bubble")
                    }
                    Button { moving = true } label: {
                        Label(L10n.t("content_move_action"), systemImage: "folder")
                    }
                    Button(role: .destructive) { confirmTrash = true } label: {
                        Label(L10n.t("content_trash_action"), systemImage: "trash")
                    }
                }
            } label: {
                Label(L10n.t("common_more_action"), systemImage: "ellipsis.circle")
            }
            .confirmationDialog(L10n.t("content_trash_confirm", content.name), isPresented: $confirmTrash, titleVisibility: .visible) {
                Button(L10n.t("content_trash_action"), role: .destructive) {
                    Task { await locationAction { try await $0.trash(nodeID: content.location.id) } }
                }
            }
            .sheet(isPresented: $showingVersions) {
                VersionsView(services: services, content: content)
            }
            .sheet(isPresented: $showingTranslations) {
                TranslationsView(services: services, content: content) { editingDraft = $0 }
            }
            .sheet(isPresented: $moving) {
                LocationPicker(services: services, title: L10n.t("content_move_action")) { target in
                    Task { await locationAction { try await $0.move(nodeID: content.location.id, to: target.location.id) } }
                }
            }
        }
    }

    /// E3 from the reading view: a local draft of the stored content, opened in the editor.
    private func edit(_ content: ContentItem) {
        if let existing = model.currentDrafts.first(where: { $0.contentID == content.id }) {
            editingDraft = existing.id
            return
        }
        let draft = LocalDraft(siteID: services.site.id, contentID: content.id, parentLocationID: content.location.parentId,
                               classIdentifier: content.classIdentifier, className: content.className, language: content.language,
                               name: content.name)
        model.saveDraft(draft)
        editingDraft = draft.id
    }

    /// E5 actions; the server decides whether the user may (a refusal is shown, never hidden as success).
    private func locationAction(_ action: (ContentWriter) async throws -> WriteResult) async {
        do {
            let result = try await action(model.writer(for: services))
            model.toast = result.status == .trashed ? L10n.t("content_trashed_toast")
                : result.status == .pending ? L10n.t("editor_pending_toast") : L10n.t("content_action_done_toast")
            await load()
        } catch {
            model.toast = L10n.message(for: AppError.from(error))
        }
    }

    /// Links in rich text: same site → resolved and opened in the app; other sites → the browser (spec section 10).
    private func handle(_ url: URL) -> OpenURLAction.Result {
        guard services.site.isSameSite(url) else { return .systemAction }
        var path = url.path
        let basePath = services.site.baseURL.path
        if !basePath.isEmpty, path.hasPrefix(basePath) { path = String(path.dropFirst(basePath.count)) }
        if path.hasPrefix("/var/") || path.hasPrefix("/content/download") { return .systemAction }
        pushed = .path(path.isEmpty ? "/" : path)
        return .handled
    }

    private func load() async {
        if item.value == nil { item = .loading }
        do {
            let fetched: Fetched<ContentItem>
            switch destination {
            case .location(let id): fetched = try await services.reader.location(id)
            case .path(let path): fetched = try await services.reader.resolve(path: path)
            case .content(let id): fetched = try await services.reader.content(id)
            }
            item = .loaded(fetched)
            isPinned = await services.reader.isPinned(location: fetched.value.location.id)
            contentClass = try? await services.reader.contentClass(fetched.value.classIdentifier).value
            await children.reload(reader: services.reader, location: fetched.value.location.id)
            await loadBreadcrumb(fetched.value.location)
        } catch {
            if item.value == nil { item = .failed(AppError.from(error)) }
        }
    }

    private func loadBreadcrumb(_ location: ContentLocation) async {
        let root = services.site.rootLocationID
        let ids = location.pathString.split(separator: "/").compactMap { Int($0) }
        guard let rootIndex = ids.firstIndex(of: root) else { breadcrumb = []; return }
        let chain = Array(ids[rootIndex...].dropLast().suffix(4))
        var result: [(Int, String)] = []
        for id in chain {
            if let parent = try? await services.reader.location(id) { result.append((id, parent.value.name)) }
        }
        breadcrumb = result.map { (id: $0.0, name: $0.1) }
    }

    static func allImages(content: ContentItem, fields: [(identifier: String, name: String, value: FieldValue)], site: SiteDescriptor, alias: String) -> [GalleryImage] {
        var images: [GalleryImage] = []
        for field in fields {
            switch field.value {
            case .image(let image):
                images.append(GalleryImage(url: image.url(alias: alias), alt: image.alt))
            case .richText(let html, _):
                for case .image(let src, let alt, _) in RichTextParser.parse(html) {
                    if let url = site.webURL(for: src) { images.append(GalleryImage(url: url, alt: alt)) }
                }
            default: break
            }
        }
        return images
    }
}

struct IdentifiedURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct MetaLine: View {
    let content: ContentItem
    let translations: [(code: String, name: String)]

    var body: some View {
        let languageNames = content.languages.map { code in translations.first { $0.code == code }?.name ?? code }
        VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
            Text(L10n.t("content_meta_line", content.className, content.published.formatted(date: .long, time: .omitted)))
            if content.languages.count > 1 {
                Text(L10n.t("content_languages_line", languageNames.joined(separator: ", ")))
            }
        }
        .font(.subheadline)
        .foregroundStyle(Tokens.textSecondary)
        .accessibilityElement(children: .combine)
    }
}

struct BreadcrumbView: View {
    let items: [(id: Int, name: String)]
    let open: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Tokens.Space.xs) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, entry in
                    if index > 0 {
                        Image(systemName: "chevron.forward").font(.caption2).foregroundStyle(Tokens.textSecondary).accessibilityHidden(true)
                    }
                    Button(entry.name) { open(entry.id) }
                        .font(.footnote)
                        .buttonStyle(.borderless)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("content_breadcrumb_label"))
    }
}
#endif
