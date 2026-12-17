// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import ExpCore

/// Where Editor mode navigates inside a stack.
public enum EditorDestination: Hashable {
    case draft(UUID)
    case object(Int, Route.ObjectTab)
}

// MARK: - E1 My drafts

public struct DraftsView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    @State private var serverDrafts: [ServerDraft] = []
    @State private var opened: UUID?

    public init(services: SiteServices) {
        self.services = services
    }

    public var body: some View {
        List {
            ForEach(model.currentDrafts) { draft in
                NavigationLink(value: EditorDestination.draft(draft.id)) {
                    VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                        Text(draft.name.isEmpty ? draft.className : draft.name).font(.headline)
                        HStack(spacing: Tokens.Space.xs) {
                            Text(draft.className)
                            if let language = draft.language { Text(verbatim: "· \(language)") }
                            Text(verbatim: "·")
                            Text(draft.modified, format: .relative(presentation: .named))
                        }
                        .font(.subheadline)
                        .foregroundStyle(Tokens.textSecondary)
                        HStack(spacing: Tokens.Space.sm) {
                            if draft.contentID == nil {
                                badge(L10n.t("drafts_new_badge"), "sparkles", Tokens.info)
                            }
                            if draft.pendingSave {
                                badge(L10n.t("drafts_pending_badge"), "icloud.slash", Tokens.warning)
                            } else if draft.hasUnsentChanges {
                                badge(L10n.t("drafts_local_badge"), "iphone", Tokens.textSecondary)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                .accessibilityIdentifier("drafts.row")
            }
            .onDelete { offsets in
                let list = model.currentDrafts
                for index in offsets { model.removeDraft(list[index].id) }
            }
            let onDevice = Set(model.currentDrafts.compactMap { d in d.contentID.flatMap { id in d.serverVersion.map { "\(id)/\($0)" } } })
            let remote = serverDrafts.filter { !onDevice.contains("\($0.objectId)/\($0.version)") }
            if !remote.isEmpty {
                Section(L10n.t("drafts_server_heading")) {
                    ForEach(remote, id: \.version) { d in
                        Button {
                            open(d)
                        } label: {
                            VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                                Text(d.name).font(.headline).foregroundStyle(Tokens.textPrimary)
                                HStack(spacing: Tokens.Space.xs) {
                                    Text(d.classIdentifier)
                                    Text(verbatim: "· \(d.language) · v\(d.version)")
                                }
                                .font(.subheadline)
                                .foregroundStyle(Tokens.textSecondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        .accessibilityIdentifier("drafts.server.\(d.objectId)")
                    }
                }
            }
        }
        .listStyle(.plain)
        .task { await loadServerDrafts() }
        .refreshable { await loadServerDrafts() }
        .navigationDestination(item: $opened) { id in ContentEditorView(services: services, draftID: id) }
        .overlay {
            if model.currentDrafts.isEmpty && serverDrafts.isEmpty {
                StateView(systemImage: "doc.badge.ellipsis", title: L10n.t("drafts_empty_title"), message: L10n.t("drafts_empty_message"))
            }
        }
        .navigationTitle(L10n.t("drafts_title"))
    }

    /// The drafts of the requester on the site (editorial.myDrafts, gap G3), when the site offers it.
    private func loadServerDrafts() async {
        serverDrafts = (try? await model.writer(for: services).myDrafts()) ?? []
    }

    private func open(_ d: ServerDraft) {
        var draft = LocalDraft(siteID: services.site.id, contentID: d.objectId, parentLocationID: nil,
                               classIdentifier: d.classIdentifier, className: d.classIdentifier, language: d.language, name: d.name)
        draft.serverVersion = d.version
        draft.fromServerDraft = true
        draft.hasUnsentChanges = false
        model.saveDraft(draft)
        opened = draft.id
    }

    private func badge(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label(text, systemImage: symbol).font(.caption.weight(.medium)).foregroundStyle(color)
    }
}

// MARK: - E2 Create

public struct CreateContentView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    @State private var parent: ContentItem?
    @State private var classes: Loadable<[ContentClass]> = .idle
    @State private var allowedClasses: Set<String>?
    @State private var language: String?
    @State private var choosingParent = false
    @State private var opened: UUID?

    public init(services: SiteServices) {
        self.services = services
    }

    private var languages: [String] { model.currentCapabilities?.languages ?? [] }

    public var body: some View {
        Form {
            Section(L10n.t("create_parent_heading")) {
                Button {
                    choosingParent = true
                } label: {
                    HStack {
                        Label(parent?.name ?? L10n.t("create_parent_choose"), systemImage: "folder")
                            .foregroundStyle(Tokens.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(Tokens.textSecondary)
                    }
                }
                .accessibilityIdentifier("create.parent")
            }
            if languages.count > 1 {
                Section(L10n.t("create_language_heading")) {
                    Picker(L10n.t("create_language_heading"), selection: $language) {
                        ForEach(languages, id: \.self) { code in
                            Text(model.currentCapabilities?.translations.first { $0.code == code }?.name ?? code).tag(Optional(code))
                        }
                    }
                    .labelsHidden()
                }
            }
            if let parent {
                Section(L10n.t("create_class_heading")) {
                    switch classes {
                    case .idle, .loading:
                        ProgressView()
                    case .failed(let error):
                        Text(L10n.message(for: error)).foregroundStyle(Tokens.danger)
                    case .loaded(let list):
                        let shown = list.filter { allowedClasses?.contains($0.identifier) ?? true }
                        if shown.isEmpty {
                            Text(L10n.t("create_no_classes")).foregroundStyle(Tokens.textSecondary)
                        }
                        ForEach(shown, id: \.identifier) { cls in
                            Button {
                                start(cls, parent: parent)
                            } label: {
                                VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                                    Text(cls.name).foregroundStyle(Tokens.textPrimary)
                                    if let description = cls.description, !description.isEmpty {
                                        Text(description).font(.footnote).foregroundStyle(Tokens.textSecondary)
                                    }
                                }
                            }
                            .accessibilityIdentifier("create.class.\(cls.identifier)")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L10n.t("create_title"))
        .sheet(isPresented: $choosingParent) {
            LocationPicker(services: services, title: L10n.t("create_parent_heading")) { chosen in
                parent = chosen
                Task { await loadAllowed(parent: chosen) }
            }
        }
        .task {
            language = language ?? languages.first
            await loadClasses()
        }
        .navigationDestination(item: $opened) { id in
            ContentEditorView(services: services, draftID: id)
        }
    }

    private func loadClasses() async {
        guard classes.value == nil else { return }
        classes = .loading
        do {
            classes = .loaded(try await services.reader.classes().value.items.sorted { $0.name.localizedCompare($1.name) == .orderedAscending })
        } catch {
            classes = .failed(AppError.from(error))
        }
    }

    /// With the set `access`, only the classes the user may create below that parent (spec E2).
    private func loadAllowed(parent: ContentItem) async {
        allowedClasses = nil
        guard model.currentCapabilities?.featureSets.contains("access") == true else { return }
        if let answer = try? await services.operations.get("access/capabilities", query: ["nodeIds": String(parent.locationID)]),
           let node = answer["nodes"]?.arrayValue?.first {
            allowedClasses = Set(node["createClasses"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        }
    }

    private func start(_ cls: ContentClass, parent: ContentItem) {
        let draft = LocalDraft(siteID: services.site.id, parentLocationID: parent.locationID, classIdentifier: cls.identifier,
                               className: cls.name, language: language)
        model.saveDraft(draft)
        opened = draft.id
    }
}

// MARK: - E3 Edit

public struct ContentEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let services: SiteServices
    let draftID: UUID
    @State private var editor: EditorModel?
    @State private var confirmDiscard = false
    @State private var showingPreview = false

    public init(services: SiteServices, draftID: UUID) {
        self.services = services
        self.draftID = draftID
    }

    public var body: some View {
        Group {
            if let editor {
                EditorForm(editor: editor, site: services.site, services: services)
                    .toolbar { toolbar(editor) }
                    .alert(L10n.t("editor_conflict_title"), isPresented: Binding(get: { editor.conflict }, set: { editor.conflict = $0 })) {
                        Button(L10n.t("editor_conflict_reload")) {
                            Task { await reload(editor) }
                        }
                        Button(L10n.t("editor_conflict_publish_anyway"), role: .destructive) {
                            Task { await editor.publish(force: true) }
                        }
                        Button(L10n.t("common_cancel_button"), role: .cancel) {}
                    } message: {
                        Text(L10n.t("editor_conflict_message"))
                    }
                    .confirmationDialog(L10n.t("editor_discard_confirm"), isPresented: $confirmDiscard, titleVisibility: .visible) {
                        Button(L10n.t("editor_discard_action"), role: .destructive) {
                            Task { await editor.discard(); dismiss() }
                        }
                    }
                    .onChange(of: editor.finished) { _, result in
                        if result != nil { dismiss() }
                    }
                    .onDisappear { editor.stop() }
                    .sheet(isPresented: $showingPreview) { DraftPreview(editor: editor, site: services.site) }
            } else {
                StateView(systemImage: "doc.questionmark", title: L10n.t("error_notfound_message"))
            }
        }
        .navigationTitle(editor?.displayName ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: draftID) {
            guard editor == nil, let draft = model.drafts.first(where: { $0.id == draftID }) else { return }
            let e = EditorModel(draft: draft, model: model, services: services)
            editor = e
            await e.load()
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ editor: EditorModel) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if editor.isWorking { ProgressView() }
            Button {
                Task { await editor.save() }
            } label: {
                Label(L10n.t("editor_save_action"), systemImage: "square.and.arrow.down")
            }
            .keyboardShortcut("s", modifiers: .command)
            .disabled(editor.isWorking || editor.isLoading)
            .accessibilityIdentifier("editor.save")
            Button {
                Task { await editor.publish() }
            } label: {
                Label(L10n.t("editor_publish_action"), systemImage: "paperplane")
            }
            .keyboardShortcut(.return, modifiers: .command)
            .buttonStyle(.borderedProminent)
            .disabled(editor.isWorking || editor.isLoading)
            .accessibilityIdentifier("editor.publish")
            Menu {
                Button {
                    Task { await editor.preview(); showingPreview = true }
                } label: {
                    Label(L10n.t("editor_preview_action"), systemImage: "eye")
                }
                .disabled(editor.isWorking || editor.isLoading)
                Button(role: .destructive) { confirmDiscard = true } label: {
                    Label(L10n.t("editor_discard_action"), systemImage: "trash")
                }
            } label: {
                Label(L10n.t("common_more_action"), systemImage: "ellipsis.circle")
            }
        }
    }

    private func reload(_ editor: EditorModel) async {
        var fresh = editor.draft
        fresh.values = [:]
        fresh.serverVersion = nil
        fresh.baseVersion = nil
        model.saveDraft(fresh)
        let e = EditorModel(draft: fresh, model: model, services: services)
        self.editor = e
        await e.load()
    }
}

struct EditorForm: View {
    @Bindable var editor: EditorModel
    let site: SiteDescriptor
    let services: SiteServices

    var body: some View {
        if editor.isLoading && editor.fields.isEmpty {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = editor.loadError {
            StateView(error: error) { Task { await editor.load() } }
        } else {
            Form {
                if let message = editor.fieldErrors[""] {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Tokens.danger)
                            .accessibilityIdentifier("editor.formError")
                    }
                }
                if editor.draftEditingOff {
                    Section {
                        Label(L10n.t("editor_draftediting_off_toast"), systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(Tokens.textSecondary)
                    }
                }
                ForEach(editor.editableFields, id: \.identifier) { field in
                    Section {
                        FieldEditor(field: field, value: editor.binding(for: field.identifier), site: site, services: services,
                                    contentID: editor.draft.contentID, store: editor.storeUpload)
                        if let error = editor.fieldErrors[field.identifier] {
                            Text(error).font(.footnote).foregroundStyle(Tokens.danger)
                                .accessibilityLabel(L10n.t("editor_field_error_label", field.name, error))
                        }
                    } header: {
                        HStack(spacing: Tokens.Space.xxs) {
                            Text(field.name)
                            if field._required {
                                Text(verbatim: "*").foregroundStyle(Tokens.danger).accessibilityLabel(L10n.t("editor_required_label"))
                            }
                        }
                    } footer: {
                        if let description = field.description, !description.isEmpty { Text(description) }
                    }
                }
            }
            .formStyle(.grouped)
            .readingColumn()
        }
    }
}

/// The draft through the reading renderers of R3, and the preview token the site issued for the saved version.
struct DraftPreview: View {
    let editor: EditorModel
    let site: SiteDescriptor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Space.xl) {
                    Text(editor.displayName).font(.largeTitle.weight(.bold))
                    ForEach(editor.editableFields, id: \.identifier) { field in
                        if let value = Self.display(editor.draft.values[field.identifier]) {
                            FieldView(identifier: field.identifier, name: field.name, value: value, site: site,
                                      imageAlias: "original", open: { _ in }, onImage: { _ in })
                        }
                    }
                    if let token = editor.previewToken {
                        Label(L10n.t("editor_preview_token_note"), systemImage: "key")
                            .font(.footnote)
                            .foregroundStyle(Tokens.textSecondary)
                        Text(token).font(.caption.monospaced()).textSelection(.enabled).accessibilityIdentifier("preview.token")
                    }
                }
                .padding(Tokens.Space.lg)
                .readingColumn()
            }
            .navigationTitle(L10n.t("editor_preview_action"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L10n.t("common_close_button")) { dismiss() } } }
        }
    }

    static func display(_ value: EditorValue?) -> FieldValue? {
        switch value {
        case .text(let t)? where !t.isEmpty: return .text(t)
        case .richText(let html)? where !html.isEmpty: return .richText(html: html, text: "")
        case .integer(let i?)?: return .number(Double(i))
        case .decimal(let d?)?: return .number(d)
        case .boolean(let b)?: return .boolean(b)
        case .date(let d?)?, .dateTime(let d?)?: return .date(d)
        case .url(let u, let label)?: return URL(string: u).map { .link(url: $0, label: label.isEmpty ? nil : label) }
        case .keywords(let k)? where !k.isEmpty: return .tags(k)
        case .selection(let s)? where !s.isEmpty: return .selection(s)
        default: return nil
        }
    }
}

// MARK: - Field editors (spec section 9)

struct FieldEditor: View {
    let field: ContentClassField
    @Binding var value: EditorValue
    let site: SiteDescriptor
    let services: SiteServices
    let contentID: Int?
    let store: (Data, String, String) -> EditorValue.PendingUpload?

    var body: some View {
        Group {
            switch value {
            case .text(let text):
                TextField(field.name, text: Binding(get: { text }, set: { value = .text($0) }),
                          axis: field.datatype == "eztext" ? .vertical : .horizontal)
                    .lineLimit(field.datatype == "eztext" ? 3...12 : 1...1)
                    #if os(iOS)
                    .keyboardType(field.datatype == "ezemail" ? .emailAddress : .default)
                    .textInputAutocapitalization(field.datatype == "ezemail" ? .never : .sentences)
                    #endif
            case .richText(let html):
                RichTextFieldEditor(html: html) { value = .richText($0) }
            case .integer(let number):
                TextField(field.name, value: Binding(get: { number }, set: { value = .integer($0) }), format: .number)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
            case .decimal(let number):
                TextField(field.name, value: Binding(get: { number }, set: { value = .decimal($0) }), format: .number)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
            case .boolean(let flag):
                Toggle(field.name, isOn: Binding(get: { flag }, set: { value = .boolean($0) }))
            case .date(let date):
                OptionalDatePicker(title: field.name, date: date, components: [.date]) { value = .date($0) }
            case .dateTime(let date):
                OptionalDatePicker(title: field.name, date: date, components: [.date, .hourAndMinute]) { value = .dateTime($0) }
            case .time(let seconds):
                OptionalDatePicker(title: field.name, date: seconds.map { Calendar.current.startOfDay(for: Date()).addingTimeInterval(TimeInterval($0)) },
                                   components: [.hourAndMinute]) { date in
                    value = .time(date.map { Int($0.timeIntervalSince(Calendar.current.startOfDay(for: $0))) })
                }
            case .url(let url, let label):
                TextField(L10n.t("editor_url_placeholder"), text: Binding(get: { url }, set: { value = .url($0, label: label) }))
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                TextField(L10n.t("editor_url_label_placeholder"), text: Binding(get: { label }, set: { value = .url(url, label: $0) }))
            case .selection(let selected):
                ForEach(field.options ?? [], id: \.id) { option in
                    let name = option.name ?? String(option.id)
                    Toggle(name, isOn: Binding(get: { selected.contains(name) }, set: { on in
                        value = .selection(on ? selected + [name] : selected.filter { $0 != name })
                    }))
                }
            case .relation(let id):
                RelationEditor(ids: id.map { [$0] } ?? [], multiple: false, services: services) { value = .relation($0.first) }
            case .relations(let ids):
                RelationEditor(ids: ids, multiple: true, services: services) { value = .relations($0) }
            case .keywords(let words):
                KeywordEditor(words: words) { value = .keywords($0) }
            case .file(let upload, let alt):
                FileFieldEditor(datatype: field.datatype, upload: upload, alt: alt, store: store) { value = .file($0, alt: $1) }
            case .unsupported(let text):
                VStack(alignment: .leading, spacing: Tokens.Space.sm) {
                    Text(text.isEmpty ? L10n.t("editor_generic_empty") : text)
                        .foregroundStyle(Tokens.textSecondary)
                        .textSelection(.enabled)
                    if let contentID, let url = site.webURL(for: "content/edit/\(contentID)") {
                        Link(L10n.t("editor_generic_edit_web"), destination: url)
                    }
                }
            }
        }
        .accessibilityIdentifier("editor.field.\(field.identifier)")
    }
}

struct OptionalDatePicker: View {
    let title: String
    let date: Date?
    let components: DatePickerComponents
    let set: (Date?) -> Void

    var body: some View {
        Toggle(title, isOn: Binding(get: { date != nil }, set: { set($0 ? (date ?? Date()) : nil) }))
        if let date {
            DatePicker(title, selection: Binding(get: { date }, set: { set($0) }), displayedComponents: components)
                .labelsHidden()
        }
    }
}

/// Rich text: a plain-text editor with headings, bold, italic, links, lists and quotes (RichTextMarkup), sent as
/// simple HTML. A preview shows the result through the reading renderer.
struct RichTextFieldEditor: View {
    let html: String
    let set: (String) -> Void
    @State private var markup = ""
    @State private var loaded = false
    @State private var preview = false

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.sm) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Tokens.Space.xs) {
                    tool("H2", "editor_rt_heading") { insertLinePrefix("## ") }
                    tool("B", "editor_rt_bold") { wrap("**") }
                    tool("I", "editor_rt_italic") { wrap("*") }
                    toolSymbol("link", "editor_rt_link") { markup += "[text](https://)" ; commit() }
                    toolSymbol("list.bullet", "editor_rt_bullets") { insertLinePrefix("- ") }
                    toolSymbol("list.number", "editor_rt_numbers") { insertLinePrefix("1. ") }
                    toolSymbol("text.quote", "editor_rt_quote") { insertLinePrefix("> ") }
                    Spacer(minLength: Tokens.Space.md)
                    Toggle(L10n.t("editor_rt_preview"), isOn: $preview).toggleStyle(.button)
                }
            }
            if preview {
                RichTextView(html: RichTextMarkup.html(fromMarkup: markup), site: nil)
                    .padding(.vertical, Tokens.Space.sm)
            } else {
                TextEditor(text: Binding(get: { markup }, set: { markup = $0; commit() }))
                    .font(.body)
                    .frame(minHeight: 160)
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel(L10n.t("editor_rt_label"))
            }
        }
        .onAppear {
            if !loaded {
                markup = RichTextMarkup.markup(fromHTML: html)
                loaded = true
            }
        }
    }

    private func commit() { set(RichTextMarkup.html(fromMarkup: markup)) }

    private func wrap(_ marker: String) {
        markup += marker + L10n.t("editor_rt_text_placeholder") + marker
        commit()
    }

    private func insertLinePrefix(_ prefix: String) {
        if !markup.isEmpty && !markup.hasSuffix("\n") { markup += "\n\n" }
        markup += prefix
        commit()
    }

    private func tool(_ text: String, _ key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(text).font(.callout.weight(.bold)).frame(minWidth: 32, minHeight: 32) }
            .buttonStyle(.bordered)
            .accessibilityLabel(L10n.t(key))
    }

    private func toolSymbol(_ symbol: String, _ key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(minWidth: 32, minHeight: 32) }
            .buttonStyle(.bordered)
            .accessibilityLabel(L10n.t(key))
    }
}

struct KeywordEditor: View {
    let words: [String]
    let set: ([String]) -> Void
    @State private var entry = ""

    var body: some View {
        if !words.isEmpty {
            FlowLayout(spacing: Tokens.Space.sm) {
                ForEach(words, id: \.self) { word in
                    Button {
                        set(words.filter { $0 != word })
                    } label: {
                        Label(word, systemImage: "xmark.circle.fill").labelStyle(.titleAndIcon).font(.subheadline)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.t("editor_keyword_remove", word))
                }
            }
        }
        HStack {
            TextField(L10n.t("editor_keyword_placeholder"), text: $entry)
                .onSubmit(add)
            Button(L10n.t("editor_keyword_add"), action: add).disabled(entry.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func add() {
        let new = entry.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !words.contains($0) }
        set(words + new)
        entry = ""
    }
}

/// Relations: the chosen objects by name, a picker with search, reorder and remove.
struct RelationEditor: View {
    let ids: [Int]
    let multiple: Bool
    let services: SiteServices
    let set: ([Int]) -> Void
    @State private var names: [Int: String] = [:]
    @State private var picking = false

    var body: some View {
        ForEach(ids, id: \.self) { id in
            HStack {
                Image(systemName: "doc.text").accessibilityHidden(true)
                Text(names[id] ?? "#\(id)")
                Spacer()
                Button {
                    set(ids.filter { $0 != id })
                } label: {
                    Image(systemName: "minus.circle.fill").foregroundStyle(Tokens.danger)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L10n.t("editor_relation_remove", names[id] ?? "#\(id)"))
            }
        }
        .onMove { from, to in
            var list = ids
            list.move(fromOffsets: from, toOffset: to)
            set(list)
        }
        Button {
            picking = true
        } label: {
            Label(multiple || ids.isEmpty ? L10n.t("editor_relation_add") : L10n.t("editor_relation_change"), systemImage: "plus.circle")
        }
        .sheet(isPresented: $picking) {
            ContentSearchPicker(services: services) { item in
                names[item.id] = item.name
                set(multiple ? ids + [item.id] : [item.id])
            }
        }
        .task(id: ids) {
            for id in ids where names[id] == nil {
                if let item = try? await services.reader.content(id).value { names[id] = item.name }
            }
        }
    }
}

/// Image and file fields: pick from the photo library or files; alt text for images (spec section 12).
struct FileFieldEditor: View {
    let datatype: String
    let upload: EditorValue.PendingUpload?
    let alt: String
    let store: (Data, String, String) -> EditorValue.PendingUpload?
    let set: (EditorValue.PendingUpload?, String) -> Void
    @State private var photo: PhotosPickerItem?
    @State private var importing = false

    var isImage: Bool { datatype == "ezimage" }

    var body: some View {
        if let upload {
            HStack {
                if isImage, let image = PlatformImage.load(path: upload.localPath) {
                    image.resizable().scaledToFill().frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.sm))
                        .accessibilityHidden(true)
                }
                Text(upload.fileName).lineLimit(1)
                Spacer()
                Button(L10n.t("saved_offline_remove_button")) { set(nil, alt) }.buttonStyle(.borderless)
            }
        }
        if isImage {
            PhotosPicker(selection: $photo, matching: .images) {
                Label(L10n.t("editor_image_pick"), systemImage: "photo.on.rectangle")
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        let type = item.supportedContentTypes.first
                        let ext = type?.preferredFilenameExtension ?? "jpg"
                        if let stored = store(data, "image.\(ext)", type?.preferredMIMEType ?? "image/jpeg") { set(stored, alt) }
                    }
                }
            }
            TextField(L10n.t("editor_image_alt_placeholder"), text: Binding(get: { alt }, set: { set(upload, $0) }), axis: .vertical)
        }
        Button {
            importing = true
        } label: {
            Label(L10n.t("editor_file_pick"), systemImage: "doc.badge.plus")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: isImage ? [.image] : [.item]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                if let stored = store(data, url.lastPathComponent, mime) { set(stored, alt) }
            }
        }
    }
}

enum PlatformImage {
    static func load(path: String) -> Image? {
        #if canImport(UIKit)
        return UIImage(contentsOfFile: path).map { Image(uiImage: $0) }
        #elseif canImport(AppKit)
        return NSImage(contentsOfFile: path).map { Image(nsImage: $0) }
        #else
        return nil
        #endif
    }
}

// MARK: - Pickers

/// Picks a location by browsing the tree (E2 step 1, E5 move and add location).
struct LocationPicker: View {
    let services: SiteServices
    let title: String
    let choose: (ContentItem) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            LocationPickerLevel(services: services, locationID: services.site.rootLocationID, choose: { item in
                choose(item)
                dismiss()
            })
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.t("common_cancel_button")) { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 520)
        #endif
    }
}

struct LocationPickerLevel: View {
    let services: SiteServices
    let locationID: Int
    let choose: (ContentItem) -> Void
    @State private var current: ContentItem?
    @State private var loader = ChildrenLoader()

    var body: some View {
        List {
            if let current {
                Section {
                    Button {
                        choose(current)
                    } label: {
                        Label(L10n.t("picker_choose_here", current.name), systemImage: "checkmark.circle")
                    }
                    .accessibilityIdentifier("picker.chooseHere")
                }
            }
            Section {
                ForEach(loader.items, id: \.locationID) { item in
                    NavigationLink {
                        LocationPickerLevel(services: services, locationID: item.locationID, choose: choose)
                    } label: {
                        Text(item.name)
                    }
                    .onAppear {
                        if item.locationID == loader.items.last?.locationID {
                            Task { await loader.loadMore(reader: services.reader, location: locationID) }
                        }
                    }
                }
            }
        }
        .navigationTitle(current?.name ?? "")
        .task {
            current = try? await services.reader.location(locationID).value
            await loader.reload(reader: services.reader, location: locationID)
        }
    }
}

/// Picks content by search (relations).
struct ContentSearchPicker: View {
    let services: SiteServices
    let choose: (ContentItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = SearchModel()

    var body: some View {
        NavigationStack {
            List(search.results, id: \.locationID) { item in
                Button {
                    choose(item)
                    dismiss()
                } label: {
                    VStack(alignment: .leading) {
                        Text(item.name).foregroundStyle(Tokens.textPrimary)
                        Text(item.className).font(.footnote).foregroundStyle(Tokens.textSecondary)
                    }
                }
            }
            .searchable(text: $search.query, prompt: Text(L10n.t("search_field_prompt")))
            .onChange(of: search.query) { search.schedule(reader: services.reader) { _ in } }
            .navigationTitle(L10n.t("picker_content_title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.t("common_cancel_button")) { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 520)
        #endif
    }
}

// MARK: - E6 Translations

/// The languages of an object against the languages of the installation; translate opens E3 prefilled with the main
/// language (spec E6). Removing a translation is gap G5.
struct TranslationsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let services: SiteServices
    let content: ContentItem
    let open: (UUID) -> Void
    var embedded = false

    private var translations: [(code: String, name: String)] { model.currentCapabilities?.translations ?? [] }

    var body: some View {
        wrap {
            List {
                Section(L10n.t("translations_existing_heading")) {
                    ForEach(content.languages, id: \.self) { code in
                        HStack {
                            Text(name(code))
                            Spacer()
                            if code == content.mainLanguage {
                                Text(L10n.t("translations_main_badge")).font(.caption).foregroundStyle(Tokens.textSecondary)
                            }
                        }
                    }
                }
                let missing = translations.map(\.code).filter { !content.languages.contains($0) }
                if !missing.isEmpty {
                    Section(L10n.t("translations_add_heading")) {
                        ForEach(missing, id: \.self) { code in
                            Button {
                                translate(into: code)
                            } label: {
                                Label(L10n.t("translations_translate_into", name(code)), systemImage: "character.bubble")
                            }
                        }
                    }
                }
            }
            .navigationTitle(L10n.t("translations_title"))
        }
    }

    /// In a sheet with its own stack and Close button; embedded as a tab of the object screen without them.
    @ViewBuilder
    private func wrap<Inner: View>(@ViewBuilder _ inner: () -> Inner) -> some View {
        if embedded {
            inner()
        } else {
            NavigationStack {
                inner()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L10n.t("common_close_button")) { dismiss() } } }
            }
        }
    }

    private func name(_ code: String) -> String {
        translations.first { $0.code == code }?.name ?? code
    }

    private func translate(into code: String) {
        var draft = LocalDraft(siteID: services.site.id, contentID: content.id, parentLocationID: content.location?.parentId,
                               classIdentifier: content.classIdentifier, className: content.className, language: code,
                               name: content.name)
        draft.isTranslation = true
        model.saveDraft(draft)
        if !embedded { dismiss() }
        open(draft.id)
    }
}

// MARK: - E4 Media

public struct MediaUploadView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    @State private var items: [PhotosPickerItem] = []
    @State private var queue: [QueuedImage] = []
    @State private var folder: ContentItem?
    @State private var choosingFolder = false
    @State private var importing = false

    struct QueuedImage: Identifiable {
        let id = UUID()
        var data: Data
        var fileName: String
        var mimeType: String
        var name: String
        var alt = ""
        var decorative = false
        var state: Phase = .ready

        enum Phase: Equatable { case ready, uploading, done, failed(String) }
    }

    public init(services: SiteServices) {
        self.services = services
    }

    private var requireAlt: Bool { model.config.features.requireAltText }

    public var body: some View {
        Form {
            Section(L10n.t("media_folder_heading")) {
                Button {
                    choosingFolder = true
                } label: {
                    Label(folder?.name ?? L10n.t("create_parent_choose"), systemImage: "folder")
                }
            }
            Section {
                PhotosPicker(selection: $items, maxSelectionCount: 20, matching: .images) {
                    Label(L10n.t("media_pick_photos"), systemImage: "photo.on.rectangle.angled")
                }
                Button {
                    importing = true
                } label: {
                    Label(L10n.t("editor_file_pick"), systemImage: "doc.badge.plus")
                }
            }
            ForEach($queue) { $image in
                Section {
                    HStack(alignment: .top, spacing: Tokens.Space.md) {
                        PreviewImage(data: image.data)
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.sm))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading) {
                            TextField(L10n.t("media_name_placeholder"), text: $image.name)
                            TextField(L10n.t("editor_image_alt_placeholder"), text: $image.alt, axis: .vertical)
                                .disabled(image.decorative)
                            Toggle(L10n.t("media_decorative_toggle"), isOn: $image.decorative)
                        }
                    }
                    switch image.state {
                    case .uploading: ProgressView(L10n.t("media_uploading"))
                    case .done: Label(L10n.t("media_done"), systemImage: "checkmark.circle.fill").foregroundStyle(Tokens.success)
                    case .failed(let message): Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tokens.danger)
                    case .ready: EmptyView()
                    }
                }
            }
            if !queue.isEmpty {
                Section {
                    Button(L10n.t("media_upload_action")) { Task { await uploadAll() } }
                        .disabled(folder == nil || queue.contains { needsAlt($0) } || queue.allSatisfy { $0.state == .done })
                    if queue.contains(where: needsAlt) {
                        Text(L10n.t("media_alt_required")).font(.footnote).foregroundStyle(Tokens.textSecondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L10n.t("media_title"))
        .onChange(of: items) { _, picked in
            Task {
                for item in picked {
                    guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                    let type = item.supportedContentTypes.first
                    let ext = type?.preferredFilenameExtension ?? "jpg"
                    queue.append(QueuedImage(data: data, fileName: "image-\(queue.count + 1).\(ext)", mimeType: type?.preferredMIMEType ?? "image/jpeg",
                                             name: ""))
                }
                items = []
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    queue.append(QueuedImage(data: data, fileName: url.lastPathComponent,
                                             mimeType: UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "image/jpeg",
                                             name: url.deletingPathExtension().lastPathComponent))
                }
            }
        }
        .sheet(isPresented: $choosingFolder) {
            LocationPicker(services: services, title: L10n.t("media_folder_heading")) { folder = $0 }
        }
        .task {
            if folder == nil, let id = model.config.media.defaultParentLocationId {
                folder = try? await services.reader.location(id).value
            }
        }
    }

    private func needsAlt(_ image: QueuedImage) -> Bool {
        requireAlt && !image.decorative && image.alt.trimmingCharacters(in: .whitespaces).isEmpty && image.state != .done
    }

    private func uploadAll() async {
        guard let folder else { return }
        let writer = model.writer(for: services)
        for index in queue.indices where queue[index].state != .done {
            queue[index].state = .uploading
            let image = queue[index]
            do {
                let result = try await writer.uploadImage(data: image.data, fileName: image.fileName, mimeType: image.mimeType,
                                                          parentID: folder.locationID, name: image.name,
                                                          alt: image.decorative ? "" : image.alt, language: nil)
                queue[index].state = result.status == .cancelled ? .failed(L10n.t("editor_cancelled_message")) : .done
            } catch {
                queue[index].state = .failed(L10n.message(for: AppError.from(error)))
            }
        }
        AccessibilityNotification.Announcement(L10n.t("media_done")).post()
    }
}

struct PreviewImage: View {
    let data: Data

    var body: some View {
        #if canImport(UIKit)
        if let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFill() } else { Tokens.surfaceSunken }
        #elseif canImport(AppKit)
        if let image = NSImage(data: data) { Image(nsImage: image).resizable().scaledToFill() } else { Tokens.surfaceSunken }
        #endif
    }
}
#endif
