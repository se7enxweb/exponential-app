// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

/// The explanation card of spec section 15: the feature set is off on this site, and how an administrator switches
/// it on. Never a broken screen.
struct FeatureSetOffView: View {
    let featureSet: String

    var body: some View {
        ContentUnavailableView {
            Label(L10n.t("admin_set_off_title"), systemImage: "power")
        } description: {
            VStack(spacing: Tokens.Space.sm) {
                Text(L10n.t("admin_set_off_message"))
                Text(verbatim: "rest.ini [ApiOperationSettings]\nEnabledSetList[]=\(featureSet)")
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
            }
        }
        .accessibilityIdentifier("admin.setOff.\(featureSet)")
    }
}

/// Loads one JSON answer for an admin screen, with the states every screen shares.
@MainActor
@Observable
final class AdminLoader {
    var answer: JSONValue?
    var error: AppError?
    var isLoading = false

    func load(_ fetch: () async throws -> JSONValue) async {
        isLoading = true
        defer { isLoading = false }
        do {
            answer = try await fetch()
            error = nil
        } catch {
            self.error = AppError.from(error)
        }
    }
}

/// A JSON answer shown as label and value rows: what the operation answered, nothing invented.
struct JSONRows: View {
    let value: JSONValue
    var depth = 0

    var body: some View {
        switch value {
        case .dictionary(let d):
            ForEach(d.keys.sorted(), id: \.self) { key in
                if let child = d[key] {
                    switch child {
                    case .dictionary, .array:
                        if depth < 2 {
                            DisclosureGroup(FieldInterpreter.humanize(key)) {
                                JSONRows(value: child, depth: depth + 1)
                            }
                        }
                    default:
                        LabeledContent(FieldInterpreter.humanize(key), value: FieldInterpreter.describe(child))
                    }
                }
            }
        case .array(let items):
            ForEach(Array(items.prefix(50).enumerated()), id: \.offset) { _, item in
                if case .dictionary(let d) = item, let name = (d["name"] ?? d["title"] ?? d["label"])?.stringValue {
                    DisclosureGroup(name) { JSONRows(value: item, depth: depth + 1) }
                } else {
                    Text(FieldInterpreter.describe(item)).font(.callout)
                }
            }
        default:
            Text(FieldInterpreter.describe(value))
        }
    }
}

private extension AppModel {
    func setIsOn(_ set: String?) -> Bool {
        guard let set else { return true }
        return currentCapabilities?.featureSets.contains(set) ?? false
    }

    func admin(_ services: SiteServices) -> AdminService {
        AdminService(operations: services.operations)
    }
}

// MARK: - A1 Dashboard

public struct AdminDashboardView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    let open: (ShellSection) -> Void
    @State private var health: JSONValue?
    @State private var inbox: JSONValue?
    @State private var unread: Int?
    @State private var published: Int?
    @State private var popular: [JSONValue] = []
    @State private var cache: JSONValue?

    public init(services: SiteServices, open: @escaping (ShellSection) -> Void) {
        self.services = services
        self.open = open
    }

    public var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: Tokens.Space.lg)], spacing: Tokens.Space.lg) {
                if model.setIsOn("health") {
                    tile("admin_tile_health", "heart.text.square", section: .system,
                         value: health.flatMap(AdminService.healthIsOK).map { $0 ? L10n.t("admin_health_ok") : L10n.t("admin_health_problem") },
                         tint: health.flatMap(AdminService.healthIsOK).map { $0 ? Tokens.success : Tokens.danger })
                }
                if model.setIsOn("editorial") {
                    tile("admin_tile_approvals", "checkmark.seal", section: .approvals,
                         value: inbox.map { String($0["waitingForMe"]?.asInt ?? AdminService.items($0).count) }, tint: nil)
                }
                if model.setIsOn("notifications") {
                    tile("admin_tile_notifications", "bell", section: .notifications, value: unread.map(String.init), tint: nil)
                }
                if model.setIsOn("analytics") {
                    tile("admin_tile_published", "chart.bar", section: nil, value: published.map(String.init), tint: nil)
                }
                if model.setIsOn("cache") {
                    tile("admin_tile_cache", "internaldrive", section: .cache,
                         value: cache.map { ($0["enabled"]?.asBool ?? $0["httpCache"]?["enabled"]?.asBool ?? true) ? L10n.t("admin_cache_on") : L10n.t("admin_cache_off") },
                         tint: nil)
                }
            }
            if !popular.isEmpty {
                VStack(alignment: .leading, spacing: Tokens.Space.sm) {
                    Text(L10n.t("admin_popular_heading")).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    ForEach(Array(popular.enumerated()), id: \.offset) { _, entry in
                        HStack {
                            Text(entry["name"]?.stringValue ?? "#\(entry["nodeId"]?.asInt ?? 0)")
                            Spacer()
                            Text(String(entry["views"]?.asInt ?? entry["count"]?.asInt ?? 0)).monospacedDigit().foregroundStyle(Tokens.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                        Divider()
                    }
                }
                .padding(Tokens.Space.lg)
                .cardBackground()
            }
        }
        .contentMargins(Tokens.Space.lg, for: .scrollContent)
        .navigationTitle(L10n.t("admin_dashboard_title"))
        .task { await refreshLoop() }
        .refreshable { await refresh() }
    }

    /// Pull to refresh, and every 60 s while visible (spec A1).
    private func refreshLoop() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(60))
        }
    }

    private func refresh() async {
        let admin = model.admin(services)
        if model.setIsOn("health") { health = try? await admin.healthStatus() }
        if model.setIsOn("editorial") { inbox = try? await admin.inbox() }
        if model.setIsOn("notifications") { unread = try? await admin.unreadCount() }
        if model.setIsOn("analytics") {
            if let answer = try? await admin.publishing(days: 7) { published = AdminService.publishedTotal(answer) }
            if let answer = try? await admin.popular() { popular = AdminService.items(answer) }
        }
        if model.setIsOn("cache") { cache = try? await admin.cacheStatus() }
    }

    private func tile(_ key: String, _ symbol: String, section: ShellSection?, value: String?, tint: Color?) -> some View {
        Button {
            if let section { open(section) }
        } label: {
            VStack(alignment: .leading, spacing: Tokens.Space.sm) {
                Label(L10n.t(key), systemImage: symbol).font(.headline).foregroundStyle(Tokens.textPrimary)
                Text(value ?? "–")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(tint ?? Tokens.textPrimary)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Tokens.Space.lg)
            .cardBackground()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("admin.tile.\(key)")
    }
}

// MARK: - A2 Approvals

public struct ApprovalsView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    @State private var loader = AdminLoader()
    @State private var commentFor: Int?
    @State private var comment = ""
    @State private var decision: Decision = .comment

    enum Decision { case approve, reject, comment }

    public init(services: SiteServices) {
        self.services = services
    }

    public var body: some View {
        Group {
            if !model.setIsOn("editorial") {
                FeatureSetOffView(featureSet: "editorial")
            } else {
                List {
                    ForEach(Array(AdminService.items(loader.answer ?? .null).enumerated()), id: \.offset) { _, item in
                        let id = item["id"]?.asInt ?? 0
                        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                            Text(item["title"]?.stringValue ?? item["name"]?.stringValue ?? item["objectName"]?.stringValue ?? "#\(id)")
                                .font(.headline)
                            HStack(spacing: Tokens.Space.xs) {
                                if let state = item["state"]?.stringValue ?? item["status"]?.stringValue { Text(state) }
                                if let version = item["version"]?.asInt { Text(verbatim: "· v\(version)") }
                                if item["waitingForMe"]?.asBool == true || item["isApprover"]?.asBool == true {
                                    Label(L10n.t("admin_waiting_for_me"), systemImage: "person.crop.circle.badge.exclamationmark")
                                        .foregroundStyle(Tokens.warning)
                                }
                            }
                            .font(.subheadline)
                            .foregroundStyle(Tokens.textSecondary)
                            if let objectID = item["objectId"]?.asInt {
                                NavigationLink(value: ReaderDestination.content(objectID)) {
                                    Label(L10n.t("admin_open_content"), systemImage: "doc.text")
                                }
                                .font(.callout)
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button { ask(id, .approve) } label: { Label(L10n.t("admin_approve_action"), systemImage: "checkmark") }.tint(Tokens.success)
                        }
                        .swipeActions(edge: .trailing) {
                            Button { ask(id, .reject) } label: { Label(L10n.t("admin_reject_action"), systemImage: "xmark") }.tint(Tokens.danger)
                            Button { ask(id, .comment) } label: { Label(L10n.t("admin_comment_action"), systemImage: "text.bubble") }
                        }
                        .contextMenu {
                            Button { ask(id, .approve) } label: { Label(L10n.t("admin_approve_action"), systemImage: "checkmark") }
                            Button { ask(id, .reject) } label: { Label(L10n.t("admin_reject_action"), systemImage: "xmark") }
                            Button { ask(id, .comment) } label: { Label(L10n.t("admin_comment_action"), systemImage: "text.bubble") }
                        }
                    }
                }
                .overlay {
                    if let error = loader.error {
                        StateView(error: error) { Task { await reload() } }
                    } else if loader.answer != nil && AdminService.items(loader.answer!).isEmpty {
                        StateView(systemImage: "checkmark.seal", title: L10n.t("admin_approvals_empty"))
                    }
                }
                .task { await reload() }
                .refreshable { await reload() }
                .alert(title(for: decision), isPresented: Binding(get: { commentFor != nil }, set: { if !$0 { commentFor = nil } })) {
                    TextField(L10n.t("admin_comment_placeholder"), text: $comment)
                    Button(title(for: decision)) { Task { await decide() } }
                    Button(L10n.t("common_cancel_button"), role: .cancel) {}
                }
            }
        }
        .navigationTitle(L10n.t("nav_approvals_tab"))
    }

    private func title(for decision: Decision) -> String {
        switch decision {
        case .approve: return L10n.t("admin_approve_action")
        case .reject: return L10n.t("admin_reject_action")
        case .comment: return L10n.t("admin_comment_action")
        }
    }

    private func ask(_ id: Int, _ d: Decision) {
        decision = d
        comment = ""
        commentFor = id
    }

    private func reload() async {
        await loader.load { try await model.admin(services).inbox() }
    }

    private func decide() async {
        guard let id = commentFor else { return }
        let admin = model.admin(services)
        let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch decision {
            case .approve: _ = try await admin.approve(item: id, comment: text.isEmpty ? nil : text)
            case .reject: _ = try await admin.reject(item: id, comment: text.isEmpty ? nil : text)
            case .comment:
                guard !text.isEmpty else { return }
                _ = try await admin.comment(item: id, text: text)
            }
            model.toast = L10n.t("content_action_done_toast")
            await reload()
        } catch {
            model.toast = L10n.message(for: AppError.from(error))
        }
    }
}

// MARK: - A3 Notifications

public struct NotificationsView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    @State private var loader = AdminLoader()
    @State private var unreadOnly = false

    public init(services: SiteServices) {
        self.services = services
    }

    public var body: some View {
        Group {
            if !model.setIsOn("notifications") {
                FeatureSetOffView(featureSet: "notifications")
            } else {
                List {
                    Picker(L10n.t("saved_segment_label"), selection: $unreadOnly) {
                        Text(L10n.t("admin_notifications_all")).tag(false)
                        Text(L10n.t("admin_notifications_unread")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    ForEach(Array(AdminService.items(loader.answer ?? .null).enumerated()), id: \.offset) { _, item in
                        let id = item["id"]?.asInt ?? 0
                        let read = item["read"]?.asBool ?? false
                        HStack(alignment: .top, spacing: Tokens.Space.md) {
                            Circle().fill(read ? Color.clear : model.brand.accent).frame(width: 8, height: 8).padding(.top, 6)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                                Text(item["title"]?.stringValue ?? item["label"]?.stringValue ?? "").font(read ? .body : .body.weight(.semibold))
                                if let text = item["text"]?.stringValue, !text.isEmpty {
                                    Text(text).font(.subheadline).foregroundStyle(Tokens.textSecondary).lineLimit(3)
                                }
                                if let created = item["created"]?.stringValue, let date = FieldInterpreter.parseISODate(created) {
                                    Text(date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(Tokens.textSecondary)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(read ? "" : L10n.t("admin_notifications_unread"))
                        .swipeActions {
                            Button(role: .destructive) { act { _ = try await model.admin(services).dismiss(id) } } label: {
                                Label(L10n.t("admin_dismiss_action"), systemImage: "trash")
                            }
                            Button { act { _ = try await model.admin(services).markRead(id, read: !read) } } label: {
                                Label(read ? L10n.t("admin_mark_unread_action") : L10n.t("admin_mark_read_action"), systemImage: read ? "envelope.badge" : "envelope.open")
                            }
                        }
                        .contextMenu {
                            Button { act { _ = try await model.admin(services).markRead(id, read: !read) } } label: {
                                Label(read ? L10n.t("admin_mark_unread_action") : L10n.t("admin_mark_read_action"), systemImage: "envelope.open")
                            }
                            Button(role: .destructive) { act { _ = try await model.admin(services).dismiss(id) } } label: {
                                Label(L10n.t("admin_dismiss_action"), systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .overlay {
                    if let error = loader.error {
                        StateView(error: error) { Task { await reload() } }
                    } else if loader.answer != nil && AdminService.items(loader.answer!).isEmpty {
                        StateView(systemImage: "bell.slash", title: L10n.t("admin_notifications_empty"))
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button(L10n.t("admin_mark_all_read_action")) { act { _ = try await model.admin(services).markAllRead() } }
                    }
                }
                .task(id: unreadOnly) { await reload() }
                .refreshable { await reload() }
            }
        }
        .navigationTitle(L10n.t("nav_notifications_tab"))
    }

    private func reload() async {
        await loader.load { try await model.admin(services).notifications(unreadOnly: unreadOnly) }
    }

    private func act(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() } catch { model.toast = L10n.message(for: AppError.from(error)) }
            await reload()
        }
    }
}

// MARK: - A4 Users

public struct UsersView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    @State private var loader = AdminLoader()
    @State private var query = ""

    public init(services: SiteServices) {
        self.services = services
    }

    public var body: some View {
        Group {
            if !model.setIsOn("users") {
                FeatureSetOffView(featureSet: "users")
            } else {
                List(Array(AdminService.items(loader.answer ?? .null).enumerated()), id: \.offset) { _, user in
                    NavigationLink {
                        UserDetailView(services: services, userID: user["id"]?.asInt ?? 0, name: user["name"]?.stringValue ?? "")
                    } label: {
                        VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                            Text(user["name"]?.stringValue ?? "").font(.headline)
                            HStack(spacing: Tokens.Space.xs) {
                                Text(user["login"]?.stringValue ?? "")
                                if user["enabled"]?.asBool == false {
                                    Label(L10n.t("admin_user_disabled"), systemImage: "nosign").foregroundStyle(Tokens.warning)
                                }
                            }
                            .font(.subheadline)
                            .foregroundStyle(Tokens.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .searchable(text: $query, prompt: Text(L10n.t("admin_users_search_prompt")))
                .task(id: query) {
                    try? await Task.sleep(for: .milliseconds(300))
                    await loader.load { try await model.admin(services).users(query: query) }
                }
                .overlay {
                    if let error = loader.error { StateView(error: error, retry: nil) }
                }
            }
        }
        .navigationTitle(L10n.t("nav_users_tab"))
    }
}

/// A read-only profile card (spec A4; user editing is gap G8). Not cached offline.
struct UserDetailView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    let userID: Int
    let name: String
    @State private var loader = AdminLoader()

    var body: some View {
        Form {
            if let answer = loader.answer {
                JSONRows(value: answer)
            } else if let error = loader.error {
                Text(L10n.message(for: error)).foregroundStyle(Tokens.danger)
            } else {
                ProgressView()
            }
        }
        .formStyle(.grouped)
        .navigationTitle(name)
        .task { await loader.load { try await model.admin(services).user(userID) } }
    }
}

// MARK: - A5 Cache

public struct CacheView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    @State private var loader = AdminLoader()
    @State private var tags = ""
    @State private var confirmAll = false
    @State private var confirmTags = false
    @State private var lastPurge: JSONValue?

    public init(services: SiteServices) {
        self.services = services
    }

    private var tagList: [String] {
        tags.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init).filter { !$0.isEmpty }
    }

    public var body: some View {
        Group {
            if !model.setIsOn("cache") {
                FeatureSetOffView(featureSet: "cache")
            } else {
                Form {
                    Section(L10n.t("admin_cache_status_heading")) {
                        if let answer = loader.answer { JSONRows(value: answer) } else if loader.isLoading { ProgressView() }
                        if let error = loader.error { Text(L10n.message(for: error)).foregroundStyle(Tokens.danger) }
                    }
                    Section {
                        TextField(L10n.t("admin_cache_tags_placeholder"), text: $tags)
                            .autocorrectionDisabled()
                        Button(L10n.t("admin_cache_purge_tags_action")) { confirmTags = true }
                            .disabled(tagList.isEmpty)
                        Button(L10n.t("admin_cache_purge_all_action"), role: .destructive) { confirmAll = true }
                    } header: {
                        Text(L10n.t("admin_cache_purge_heading"))
                    } footer: {
                        Text(L10n.t("admin_cache_tags_footer"))
                    }
                    if let lastPurge {
                        Section(L10n.t("admin_cache_purged_heading")) { JSONRows(value: lastPurge) }
                    }
                }
                .formStyle(.grouped)
                .confirmationDialog(L10n.t("admin_cache_confirm_all"), isPresented: $confirmAll, titleVisibility: .visible) {
                    Button(L10n.t("admin_cache_purge_all_action"), role: .destructive) { Task { await purge(all: true) } }
                }
                .confirmationDialog(L10n.t("admin_cache_confirm_tags", tagList.joined(separator: ", ")), isPresented: $confirmTags, titleVisibility: .visible) {
                    Button(L10n.t("admin_cache_purge_tags_action"), role: .destructive) { Task { await purge(all: false) } }
                }
                .task { await loader.load { try await model.admin(services).cacheStatus() } }
                .refreshable { await loader.load { try await model.admin(services).cacheStatus() } }
            }
        }
        .navigationTitle(L10n.t("nav_cache_tab"))
    }

    private func purge(all: Bool) async {
        do {
            lastPurge = try await model.admin(services).purge(tags: all ? [] : tagList, all: all)
            model.toast = L10n.t("admin_cache_purged_toast")
            await loader.load { try await model.admin(services).cacheStatus() }
        } catch {
            model.toast = L10n.message(for: AppError.from(error))
        }
    }
}

// MARK: - A6 System

public struct SystemView: View {
    @Environment(AppModel.self) private var model
    let services: SiteServices
    @State private var version: APIVersion?
    @State private var health: JSONValue?
    @State private var healthError: AppError?
    @State private var copied = false

    public init(services: SiteServices) {
        self.services = services
    }

    public var body: some View {
        Form {
            Section(L10n.t("admin_system_site_heading")) {
                if let version {
                    LabeledContent(L10n.t("addsite_kernel_label"), value: version.kernel)
                    LabeledContent(L10n.t("addsite_siteaccess_label"), value: version.siteaccess)
                    LabeledContent(L10n.t("admin_system_api_label"), value: "\(version.api) · \(version.schemaHash)")
                    LabeledContent(L10n.t("admin_system_classes_label"), value: String(version.classes))
                }
                let sets = model.currentCapabilities?.featureSets.sorted() ?? []
                LabeledContent(L10n.t("admin_system_sets_label"), value: sets.isEmpty ? L10n.t("admin_system_sets_none") : sets.joined(separator: ", "))
                if let languages = model.currentCapabilities?.languages, !languages.isEmpty {
                    LabeledContent(L10n.t("admin_system_languages_label"), value: languages.joined(separator: ", "))
                }
            }
            Section(L10n.t("admin_system_checks_heading")) {
                if !model.setIsOn("health") {
                    Text(L10n.t("admin_set_off_message") + " EnabledSetList[]=health").font(.callout).foregroundStyle(Tokens.textSecondary)
                } else if let checks = health?["checks"]?.arrayValue {
                    ForEach(Array(checks.enumerated()), id: \.offset) { _, check in
                        let ok = check["ok"]?.asBool ?? false
                        Label {
                            HStack {
                                Text(check["name"]?.stringValue ?? "")
                                Spacer()
                                if let ms = check["ms"]?.asDouble { Text(String(format: "%.1f ms", ms)).foregroundStyle(Tokens.textSecondary) }
                            }
                        } icon: {
                            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.octagon.fill").foregroundStyle(ok ? Tokens.success : Tokens.danger)
                        }
                        .accessibilityValue(ok ? L10n.t("admin_health_ok") : L10n.t("admin_health_problem"))
                    }
                    if let health { DisclosureGroup(L10n.t("admin_system_details")) { JSONRows(value: health) } }
                } else if let healthError {
                    Text(L10n.message(for: healthError)).foregroundStyle(Tokens.danger)
                } else {
                    ProgressView()
                }
            }
            Section {
                Button {
                    let text = AdminService.diagnosticSummary(site: services.site, version: version, health: health,
                                                              sets: model.currentCapabilities?.featureSets ?? [])
                    #if canImport(UIKit)
                    UIPasteboard.general.string = text
                    #elseif canImport(AppKit)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    #endif
                    copied = true
                } label: {
                    Label(copied ? L10n.t("admin_system_copied") : L10n.t("admin_system_copy_action"), systemImage: copied ? "checkmark" : "doc.on.doc")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L10n.t("nav_system_tab"))
        .task {
            version = try? await services.reader.version()
            if model.setIsOn("health") {
                do { health = try await model.admin(services).healthStatus() } catch { healthError = AppError.from(error) }
            }
        }
    }
}
#endif
