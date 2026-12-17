// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

/// The destinations of the shell (spec 3.1) for the modes this build implements.
public enum ShellSection: String, CaseIterable, Identifiable, Hashable {
    case home, browse, search, saved, drafts, create, media
    case dashboard, approvals, notifications, users, cache, system, settings

    public var id: String { rawValue }

    var title: String { L10n.t("nav_\(rawValue)_tab") }

    /// SF Symbols of design/icons.json.
    var systemImage: String {
        switch self {
        case .home: return "house"
        case .browse: return "folder"
        case .search: return "magnifyingglass"
        case .saved: return "bookmark"
        case .drafts: return "doc.badge.ellipsis"
        case .create: return "plus.square"
        case .media: return "photo.stack"
        case .dashboard: return "square.grid.2x2"
        case .approvals: return "checkmark.seal"
        case .notifications: return "bell"
        case .users: return "person.2"
        case .cache: return "internaldrive"
        case .system: return "cpu"
        case .settings: return "gearshape"
        }
    }

    static func sections(for mode: AppMode, config: AppConfig) -> [ShellSection] {
        switch mode {
        case .reader:
            return config.features.bookmarks || config.features.offline ? [.home, .browse, .search, .saved] : [.home, .browse, .search]
        case .editor:
            return [.drafts, .create, .media]
        case .admin:
            return [.dashboard, .approvals, .notifications, .users, .cache, .system]
        }
    }
}

/// The root of the app: the welcome screen until there is a site, then the shell.
public struct RootView: View {
    @Environment(AppModel.self) private var model
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    let authenticator: WebAuthenticating
    @State private var addSiteURL: IdentifiedString?
    @State private var showingAbout = false

    public init(authenticator: WebAuthenticating) {
        self.authenticator = authenticator
    }

    public var body: some View {
        Group {
            if model.state.sites.isEmpty {
                WelcomeView()
            } else {
                ShellView(authenticator: authenticator)
            }
        }
        .environment(\.brand, model.brand)
        .tint(model.brand.accent)
        .preferredColorScheme(model.colorScheme)
        .overlay(alignment: .bottom) { ToastView() }
        .onOpenURL { model.open($0) }
        .task { await model.refreshCapabilities() }
        .onChange(of: model.pendingRoute, initial: true) { _, route in handleGlobal(route) }
        .sheet(item: $addSiteURL) { url in AddSiteView(initialAddress: url.value) }
        .alert(model.notice?.title ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button(L10n.t("common_ok_button")) { model.notice = nil }
        } message: {
            Text(model.notice?.message ?? "")
        }
        .sheet(isPresented: $showingAbout) {
            NavigationStack {
                AboutView(config: model.config)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L10n.t("common_close_button")) { showingAbout = false } } }
            }
        }
    }

    /// The routes that are not a place in the shell: add a site, sign in, about (spec 3.3). They work before any
    /// site exists, too.
    private func handleGlobal(_ route: Route?) {
        switch route {
        case .addSite(let url)?:
            model.pendingRoute = nil
            if model.canAddSites { addSiteURL = IdentifiedString(value: url ?? "") }
        case .signIn?:
            model.pendingRoute = nil
            if let site = model.currentSite, !model.isSignedIn(site) {
                Task { await model.signIn(site: site, using: authenticator) }
            }
        case .about?:
            model.pendingRoute = nil
            #if os(macOS)
            openWindow(id: "about")
            #else
            showingAbout = true
            #endif
        default:
            break
        }
    }
}

struct IdentifiedString: Identifiable {
    let value: String
    var id: String { value }
}

struct ShellView: View {
    @Environment(AppModel.self) private var model
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    let authenticator: WebAuthenticating
    @State private var section: ShellSection? = .home
    @State private var paths: [ShellSection: NavigationPath] = [:]

    private var isCompact: Bool {
        #if os(iOS)
        return sizeClass == .compact
        #else
        return false
        #endif
    }

    var body: some View {
        Group {
            if let services = model.currentServices {
                if isCompact {
                    tabs(services)
                } else {
                    split(services)
                }
            } else {
                ProgressView()
            }
        }
        .onChange(of: model.pendingRoute, initial: true) { _, route in
            guard let route else { return }
            switch route {
            case .addSite, .signIn, .about: return // RootView opens these
            default: break
            }
            if route.mode == .editor && !model.canEdit {
                model.toast = L10n.t("error_unauthorized_message")
            } else {
                show(route)
            }
            model.pendingRoute = nil
        }
        .onChange(of: model.state.currentSiteID) {
            paths = [:]
            section = .home
        }
        .onChange(of: model.mode) {
            section = ShellSection.sections(for: model.mode, config: model.config).first ?? .settings
        }
    }

    // MARK: Phone: tabs

    private func tabs(_ services: SiteServices) -> some View {
        TabView(selection: Binding(get: { section ?? .home }, set: { section = $0 })) {
            ForEach(ShellSection.sections(for: model.mode, config: model.config) + [.settings]) { item in
                stack(for: item, services: services)
                    .tabItem { Label(item.title, systemImage: item.systemImage) }
                    .tag(item)
                    .accessibilityIdentifier("tab.\(item.rawValue)")
            }
        }
    }

    // MARK: iPad and Mac: sidebar and detail

    private func split(_ services: SiteServices) -> some View {
        NavigationSplitView {
            List(selection: $section) {
                Section {
                    ForEach(ShellSection.sections(for: model.mode, config: model.config)) { item in
                        NavigationLink(value: item) {
                            Label(item.title, systemImage: item.systemImage)
                        }
                        .accessibilityIdentifier("sidebar.\(item.rawValue)")
                    }
                } header: {
                    SidebarHeader()
                }
                Section {
                    NavigationLink(value: ShellSection.settings) {
                        Label(ShellSection.settings.title, systemImage: ShellSection.settings.systemImage)
                    }
                    .accessibilityIdentifier("sidebar.settings")
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
            #if os(macOS)
            .listStyle(.sidebar)
            #endif
        } detail: {
            stack(for: section ?? .home, services: services)
                .id((section ?? .home).rawValue + services.site.id)
        }
    }

    private func binding(for section: ShellSection) -> Binding<NavigationPath> {
        Binding(get: { paths[section] ?? NavigationPath() }, set: { paths[section] = $0 })
    }

    private func stack(for section: ShellSection, services: SiteServices) -> some View {
        NavigationStack(path: binding(for: section)) {
            root(for: section, services: services)
                .navigationDestination(for: ReaderDestination.self) { ContentDetailView(services: services, destination: $0) }
                .navigationDestination(for: SearchRequest.self) { SearchView(services: services, initialQuery: $0.query) }
                .navigationDestination(for: EditorDestination.self) { destination in
                    switch destination {
                    case .draft(let id): ContentEditorView(services: services, draftID: id)
                    case .object(let id, let tab): ObjectView(services: services, contentID: id, tab: tab)
                    }
                }
                .toolbar {
                    if isCompact && section != .settings {
                        ToolbarItem(placement: .primaryAction) { HelpMenu() }
                        ToolbarItem(placement: .navigation) { SiteSwitcherMenu() }
                        if model.availableModes.count > 1 {
                            ToolbarItem(placement: .principal) { ModePicker().frame(maxWidth: 260) }
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private func root(for section: ShellSection, services: SiteServices) -> some View {
        switch section {
        case .home: HomeView(services: services)
        case .browse: BrowseView(services: services, locationID: services.site.rootLocationID)
        case .search: SearchView(services: services)
        case .saved: SavedView(services: services)
        case .drafts: DraftsView(services: services)
        case .create: CreateContentView(services: services)
        case .media: MediaUploadView(services: services)
        case .dashboard: AdminDashboardView(services: services) { self.section = $0 }
        case .approvals: ApprovalsView(services: services)
        case .notifications: NotificationsView(services: services)
        case .users: UsersView(services: services)
        case .cache: CacheView(services: services)
        case .system: SystemView(services: services)
        case .settings: SettingsView(authenticator: authenticator)
        }
    }

    private func show(_ route: Route) {
        switch route {
        case .home: section = .home
        case .browse(let id):
            section = .browse
            if let id, id != model.currentSite?.rootLocationID { append(ReaderDestination.location(id), to: .browse) }
        case .content(let id): section = .home; append(ReaderDestination.content(id), to: .home)
        case .location(let id): section = .home; append(ReaderDestination.location(id), to: .home)
        case .path(let p): section = .home; append(ReaderDestination.path(p), to: .home)
        case .search(let q, _): section = .search; append(SearchRequest(query: q), to: .search)
        case .saved: section = .saved
        case .settings: section = .settings
        case .drafts: section = .drafts
        case .newContent: section = .create
        case .media: section = .media
        case .object(let id, let tab):
            section = .drafts
            append(EditorDestination.object(id, tab), to: .drafts)
        case .editCurrent(let id, let language):
            section = .drafts
            Task { if let draft = await model.draftForEditing(contentID: id, language: language) { append(EditorDestination.draft(draft), to: .drafts) } }
        case .edit(let id, let version, let language):
            // A draft the app saved is resumed; the core contract reads no server drafts (gap G1), so another
            // version opens from the published content and the app says so.
            section = .drafts
            if let local = model.currentDrafts.first(where: { $0.contentID == id && $0.serverVersion == version }) {
                append(EditorDestination.draft(local.id), to: .drafts)
            } else {
                model.toast = L10n.t("route_draft_not_on_device_toast")
                Task { if let draft = await model.draftForEditing(contentID: id, language: language) { append(EditorDestination.draft(draft), to: .drafts) } }
            }
        case .admin(let screen):
            switch screen {
            case nil: section = .dashboard
            case .approvals?: section = .approvals
            case .notifications?: section = .notifications
            case .users?: section = .users
            case .cache?: section = .cache
            case .system?: section = .system
            }
        default: break
        }
    }

    private func append<T: Hashable>(_ value: T, to section: ShellSection) {
        var path = paths[section] ?? NavigationPath()
        path.append(value)
        paths[section] = path
    }
}

/// Site switcher and mode switcher at the top of the sidebar (spec 3.1).
struct SidebarHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.md) {
            SiteSwitcherMenu(showsName: true)
            if model.availableModes.count > 1 {
                ModePicker()
            }
        }
        .textCase(nil)
        .padding(.bottom, Tokens.Space.sm)
    }
}

struct ModePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Picker(L10n.t("nav_mode_label"), selection: Binding(get: { model.mode }, set: { model.setMode($0) })) {
            ForEach(model.availableModes) { mode in
                Text(L10n.t("mode_\(mode.rawValue)_name")).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

struct SiteSwitcherMenu: View {
    @Environment(AppModel.self) private var model
    var showsName = false

    var body: some View {
        Menu {
            ForEach(model.state.sites) { site in
                Button {
                    model.selectSite(site.id)
                } label: {
                    if site.id == model.state.currentSiteID {
                        Label(site.name, systemImage: "checkmark")
                    } else {
                        Text(site.name)
                    }
                }
            }
        } label: {
            HStack(spacing: Tokens.Space.sm) {
                SiteBadge(name: model.currentSite?.name ?? "")
                if showsName {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(model.currentSite?.name ?? "").font(.headline).foregroundStyle(Tokens.textPrimary)
                        Text(model.currentSite?.baseURL.host ?? "").font(.caption).foregroundStyle(Tokens.textSecondary)
                    }
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Tokens.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.t("nav_site_switcher_label", model.currentSite?.name ?? ""))
        .accessibilityIdentifier("siteSwitcher")
    }
}

/// The overflow menu of the phone layout: documentation and About (doc.exponential.earth in a third place).
struct HelpMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let links = HelpLinks(config: model.config)
        Menu {
            if let url = URL(string: links.documentation.url) {
                Link(destination: url) { Label(L10n.t("help_docs_menu_item", model.config.app.name), systemImage: "book") }
            }
            ForEach(links.tryOnline) { item in
                if let url = URL(string: item.url) { Link(destination: url) { Label(L10n.t(item.key), systemImage: "safari") } }
            }
            Button {
                model.pendingRoute = .about
            } label: {
                Label(L10n.t("settings_about_link", model.config.app.name), systemImage: "info.circle")
            }
        } label: {
            Label(L10n.t("help_menu_label"), systemImage: "questionmark.circle")
        }
        .accessibilityIdentifier("help.menu")
    }
}

/// The toast area: a short message that is also announced to VoiceOver (spec section 12, live regions).
struct ToastView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let toast = model.toast {
            Text(toast)
                .font(.callout.weight(.medium))
                .foregroundStyle(Tokens.textPrimary)
                .padding(.horizontal, Tokens.Space.lg)
                .padding(.vertical, Tokens.Space.md)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Tokens.border.opacity(0.6), lineWidth: 0.5))
                .padding(.bottom, Tokens.Space.xxxl + Tokens.Space.xl)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: toast) {
                    AccessibilityNotification.Announcement(toast).post()
                    try? await Task.sleep(for: .seconds(3))
                    withAnimation(.easeOut(duration: Tokens.Motion.screen)) { model.toast = nil }
                }
                .accessibilityIdentifier("toast")
        }
    }
}

/// First start without a configured site: what the app is, and the way to add a site.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.brand) private var brand
    @State private var adding = false

    var body: some View {
        VStack(spacing: Tokens.Space.xl) {
            Spacer()
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 64))
                .foregroundStyle(brand.primary)
                .accessibilityHidden(true)
            Text(L10n.t("welcome_title", model.config.app.name))
                .font(.largeTitle.weight(.bold))
                .multilineTextAlignment(.center)
            Text(L10n.t("welcome_message"))
                .font(.title3)
                .foregroundStyle(Tokens.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                adding = true
            } label: {
                Text(L10n.t("welcome_add_site_button")).frame(minWidth: 200, minHeight: Tokens.Size.touchTarget)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("welcome.addSite")
            Spacer()
        }
        .padding(Tokens.Space.xxxl)
        .frame(maxWidth: 560)
        .sheet(isPresented: $adding) { AddSiteView() }
    }
}
#endif
