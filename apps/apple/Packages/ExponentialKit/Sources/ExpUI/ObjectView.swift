// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

/// One screen per object with the tabs Locations (E5), Translations (E6) and Versions (E7); the routes
/// /edit/{id}/locations, /translations and /versions each open it on their tab (spec 3.3).
public struct ObjectView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    let contentID: Int
    @State private var tab: Route.ObjectTab
    @State private var content: ContentItem?
    @State private var error: AppError?
    @State private var editing: UUID?

    public init(services: SiteServices, contentID: Int, tab: Route.ObjectTab) {
        self.services = services
        self.contentID = contentID
        _tab = State(initialValue: tab)
    }

    public var body: some View {
        VStack(spacing: 0) {
            Picker(L10n.t("object_tab_label"), selection: $tab) {
                Text(L10n.t("object_locations_tab")).tag(Route.ObjectTab.locations)
                Text(L10n.t("translations_title")).tag(Route.ObjectTab.translations)
                Text(L10n.t("versions_title")).tag(Route.ObjectTab.versions)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(Tokens.Space.md)
            .accessibilityIdentifier("object.tabs")
            Group {
                if let content {
                    switch tab {
                    case .locations: LocationsPane(services: services, content: content)
                    case .translations: TranslationsView(services: services, content: content, open: { editing = $0 }, embedded: true)
                    case .versions: VersionsView(services: services, content: content, embedded: true)
                    }
                } else if let error {
                    StateView(error: error) { Task { await load() } }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .navigationTitle(content?.name ?? "")
        .task(id: contentID) { await load() }
        .navigationDestination(item: $editing) { id in ContentEditorView(services: services, draftID: id) }
    }

    private func load() async {
        do {
            content = try await services.reader.content(contentID).value
            error = nil
        } catch {
            self.error = AppError.from(error)
        }
    }
}

/// E5: every location of the object (GraphQL Content.locations of the shared ContentVersion query), with hide or
/// reveal, move, move to the trash, and adding a location.
struct LocationsPane: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    let content: ContentItem
    @State private var locations: [APIJSON] = []
    @State private var mainLocationID: Int?
    @State private var error: AppError?
    @State private var moving: Int?
    @State private var adding = false
    @State private var trashing: Int?

    var body: some View {
        List {
            ForEach(Array(locations.enumerated()), id: \.offset) { _, location in
                let id = location["id"]?.asInt ?? 0
                let hidden = location["hidden"]?.asBool ?? false
                VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                    HStack(spacing: Tokens.Space.xs) {
                        Text(location["urlAlias"]?.stringValue.map { "/" + $0 } ?? location["pathString"]?.stringValue ?? "#\(id)")
                            .font(.headline)
                        if id == mainLocationID {
                            Text(L10n.t("object_main_location_badge")).font(.caption).foregroundStyle(Tokens.textSecondary)
                        }
                    }
                    if hidden || (location["invisible"]?.asBool ?? false) {
                        Label(L10n.t("content_hidden_badge"), systemImage: "eye.slash").font(.subheadline).foregroundStyle(Tokens.warning)
                    }
                }
                .accessibilityElement(children: .combine)
                .contextMenu { actions(id: id, hidden: hidden) }
                .swipeActions { actions(id: id, hidden: hidden) }
            }
            Button {
                adding = true
            } label: {
                Label(L10n.t("object_add_location_action"), systemImage: "plus.circle")
            }
        }
        .overlay { if let error, locations.isEmpty { StateView(error: error) { Task { await load() } } } }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $adding) {
            LocationPicker(services: services, title: L10n.t("object_add_location_action")) { parent in
                Task { await run { try await $0.addLocation(contentID: content.id, parentID: parent.location.id) } }
            }
        }
        .sheet(item: Binding(get: { moving.map(IdentifiedInt.init) }, set: { moving = $0?.value })) { node in
            LocationPicker(services: services, title: L10n.t("content_move_action")) { parent in
                Task { await run { try await $0.move(nodeID: node.value, to: parent.location.id) } }
            }
        }
        .confirmationDialog(L10n.t("content_trash_confirm", content.name),
                            isPresented: Binding(get: { trashing != nil }, set: { if !$0 { trashing = nil } }), titleVisibility: .visible) {
            Button(L10n.t("content_trash_action"), role: .destructive) {
                if let id = trashing { Task { await run { try await $0.trash(nodeID: id) } } }
            }
        }
    }

    @ViewBuilder
    private func actions(id: Int, hidden: Bool) -> some View {
        Button {
            Task { await run { hidden ? try await $0.reveal(nodeID: id) : try await $0.hide(nodeID: id) } }
        } label: {
            Label(hidden ? L10n.t("content_reveal_action") : L10n.t("content_hide_action"), systemImage: hidden ? "eye" : "eye.slash")
        }
        Button { moving = id } label: { Label(L10n.t("content_move_action"), systemImage: "folder") }
        Button(role: .destructive) { trashing = id } label: { Label(L10n.t("content_trash_action"), systemImage: "trash") }
    }

    private func load() async {
        do {
            let data = try await services.graphQL.run("ContentVersion", variables: ["id": .int(content.id)])
            let object = data["content"]
            locations = object?["locations"]?.arrayValue ?? []
            mainLocationID = object?["mainLocation"]?["id"]?.asInt ?? content.mainLocationId
            error = nil
        } catch {
            // Without GraphQL the core contract still knows the main location.
            locations = [.dictionary(["id": .int(content.location.id), "pathString": .string(content.location.pathString),
                                      "urlAlias": content.location.urlAlias.map(APIJSON.string) ?? .null,
                                      "hidden": .bool(content.location.hidden), "invisible": .bool(content.location.invisible)])]
            mainLocationID = content.location.id
            self.error = AppError.from(error)
        }
    }

    private func run(_ action: (ContentWriter) async throws -> WriteResult) async {
        do {
            let result = try await action(model.writer(for: services))
            model.toast = result.status == .trashed ? L10n.t("content_trashed_toast") : L10n.t("content_action_done_toast")
            await load()
        } catch {
            model.toast = L10n.message(for: AppError.from(error))
        }
    }
}

struct IdentifiedInt: Identifiable {
    let value: Int
    var id: Int { value }
}
#endif
