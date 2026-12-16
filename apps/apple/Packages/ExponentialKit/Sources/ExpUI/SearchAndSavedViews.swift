// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

// MARK: - R4 Search

@MainActor
@Observable
final class SearchModel {
    var query = ""
    var results: [ContentItem] = []
    var total = 0
    var isSearching = false
    var error: AppError?
    var origin: FetchOrigin = .network
    var searchedQuery = ""
    private var task: Task<Void, Never>?

    /// Results as you type: 300 ms after the last key, from two characters on (spec R4).
    func schedule(reader: ContentReading, onSearched: @escaping (String) -> Void) {
        task?.cancel()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else {
            results = []
            total = 0
            error = nil
            searchedQuery = ""
            return
        }
        task = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await run(q, reader: reader)
            if !Task.isCancelled, error == nil { onSearched(q) }
        }
    }

    func run(_ q: String, reader: ContentReading) async {
        isSearching = true
        defer { isSearching = false }
        do {
            let page = try await reader.search(q, classIdentifier: nil, offset: 0, limit: 25)
            guard !Task.isCancelled else { return }
            results = page.value.items
            total = page.value.total
            origin = page.origin
            searchedQuery = q
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            self.error = AppError.from(error)
            results = []
            searchedQuery = q
        }
    }

    func loadMore(reader: ContentReading) async {
        guard results.count < total, !isSearching, !searchedQuery.isEmpty else { return }
        isSearching = true
        defer { isSearching = false }
        if let page = try? await reader.search(searchedQuery, classIdentifier: nil, offset: results.count, limit: 25) {
            results += page.value.items
        }
    }
}

public struct SearchView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    let initialQuery: String?
    @State private var search = SearchModel()

    public init(services: SiteServices, initialQuery: String? = nil) {
        self.services = services
        self.initialQuery = initialQuery
    }

    public var body: some View {
        List {
            if search.query.trimmingCharacters(in: .whitespaces).count < 2 {
                recent
            } else {
                if search.origin == .offline && !search.results.isEmpty {
                    FreshnessBanner(origin: .offline, fetchedAt: Date()).listRowSeparator(.hidden)
                }
                ForEach(search.results, id: \.location.id) { item in
                    NavigationLink(value: ReaderDestination.location(item.location.id)) {
                        ContentRow(item: item, thumbnailAlias: model.config.media.thumbnailAlias)
                    }
                    .accessibilityIdentifier("search.row.\(item.location.id)")
                    .onAppear {
                        if item.location.id == search.results.last?.location.id {
                            Task { await search.loadMore(reader: services.reader) }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay { overlay }
        .navigationTitle(L10n.t("search_title"))
        .searchable(text: $search.query, prompt: Text(L10n.t("search_field_prompt")))
        .onChange(of: search.query) {
            search.schedule(reader: services.reader) { q in model.addRecentSearch(q) }
        }
        .onSubmit(of: .search) {
            search.schedule(reader: services.reader) { q in model.addRecentSearch(q) }
        }
        .task {
            if let initialQuery, search.query.isEmpty { search.query = initialQuery }
        }
        .accessibilityIdentifier("search.list")
    }

    @ViewBuilder
    private var recent: some View {
        if !model.recentSearches.isEmpty {
            Section {
                ForEach(model.recentSearches, id: \.self) { q in
                    Button {
                        search.query = q
                    } label: {
                        Label(q, systemImage: "clock.arrow.circlepath").foregroundStyle(Tokens.textPrimary)
                    }
                }
            } header: {
                HStack {
                    Text(L10n.t("search_recent_heading"))
                    Spacer()
                    Button(L10n.t("search_recent_clear_button")) { model.clearRecentSearches() }
                        .font(.footnote)
                }
            }
        }
    }

    @ViewBuilder
    private var overlay: some View {
        let q = search.query.trimmingCharacters(in: .whitespaces)
        if q.count >= 2 {
            if let error = search.error, search.results.isEmpty {
                StateView(error: error) { search.schedule(reader: services.reader) { _ in } }
            } else if search.isSearching && search.results.isEmpty {
                ProgressView()
            } else if !search.isSearching && search.results.isEmpty && search.searchedQuery == q {
                StateView(systemImage: "magnifyingglass", title: L10n.t("search_empty_title", q))
            }
        } else if model.recentSearches.isEmpty {
            StateView(systemImage: "magnifyingglass", title: L10n.t("search_start_title"), message: L10n.t("search_start_message"))
        }
    }
}

// MARK: - R5 Saved

public struct SavedView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    @State private var segment = Segment.bookmarks
    @State private var offline: [ResponseCache.Entry] = []

    enum Segment: String, CaseIterable, Identifiable {
        case bookmarks, offline
        var id: String { rawValue }
    }

    public init(services: SiteServices) {
        self.services = services
    }

    public var body: some View {
        List {
            Picker(L10n.t("saved_segment_label"), selection: $segment) {
                Text(L10n.t("saved_bookmarks_segment")).tag(Segment.bookmarks)
                if model.config.features.offline {
                    Text(L10n.t("saved_offline_segment")).tag(Segment.offline)
                }
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)

            switch segment {
            case .bookmarks:
                ForEach(model.currentBookmarks) { bookmark in
                    NavigationLink(value: ReaderDestination.location(bookmark.locationID)) {
                        VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                            Text(bookmark.name).font(.headline)
                            Text(bookmark.addedAt, format: .dateTime.day().month(.abbreviated).year())
                                .font(.subheadline).foregroundStyle(Tokens.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .onDelete { model.removeBookmarks(at: $0) }
            case .offline:
                ForEach(offline, id: \.key) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                            Text(entry.title ?? L10n.t("saved_offline_untitled")).font(.headline)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(entry.bytes), countStyle: .file))
                                .font(.subheadline).foregroundStyle(Tokens.textSecondary)
                        }
                        Spacer()
                        Button(L10n.t("saved_offline_remove_button")) {
                            Task {
                                await services.cache?.setPinned(false, for: entry.key)
                                await reloadOffline()
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if segment == .bookmarks && model.currentBookmarks.isEmpty {
                StateView(systemImage: "bookmark", title: L10n.t("saved_bookmarks_empty_title"), message: L10n.t("saved_bookmarks_empty_message"))
            } else if segment == .offline && offline.isEmpty {
                StateView(systemImage: "arrow.down.circle", title: L10n.t("saved_offline_empty_title"), message: L10n.t("saved_offline_empty_message"))
            }
        }
        .navigationTitle(L10n.t("saved_title"))
        .task(id: segment) { await reloadOffline() }
    }

    private func reloadOffline() async {
        offline = await services.cache?.pinnedEntries ?? []
    }
}
#endif
