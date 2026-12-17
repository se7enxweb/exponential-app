// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import Observation
import ExpCore

/// The services of one site: reads, GraphQL, feature-set operations, its offline cache.
public struct SiteServices: Sendable {
    public let site: SiteDescriptor
    public let reader: ContentReading
    public let graphQL: GraphQLClient
    public let operations: OperationsClient
    public let cache: ResponseCache?
}

/// Where the app keeps its files; a UI test run uses a fresh temporary folder.
public struct AppEnvironment: Sendable {
    public var config: AppConfig
    public var secrets: SecretStore
    public var stateURL: URL?
    public var cacheDirectory: URL?
    /// Debug builds started by a UI test read recorded answers from here instead of the network.
    public var fixtureDirectory: URL?
    public var allowHTTP: Bool

    public init(config: AppConfig, secrets: SecretStore, stateURL: URL?, cacheDirectory: URL?, fixtureDirectory: URL? = nil, allowHTTP: Bool = false) {
        self.config = config
        self.secrets = secrets
        self.stateURL = stateURL
        self.cacheDirectory = cacheDirectory
        self.fixtureDirectory = fixtureDirectory
        self.allowHTTP = allowHTTP
    }

    /// The environment of the running app.
    public static func live(config: AppConfig = .load()) -> AppEnvironment {
        let fm = FileManager.default
        let support = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))?
            .appendingPathComponent(config.nativeBundleId, isDirectory: true)
        let caches = (try? fm.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true))?
            .appendingPathComponent(config.nativeBundleId, isDirectory: true)
        #if canImport(Security)
        let secrets: SecretStore = KeychainSecretStore(service: config.nativeBundleId + ".credentials")
        #else
        let secrets: SecretStore = InMemorySecretStore()
        #endif
        #if DEBUG
        let allowHTTP = true
        #else
        let allowHTTP = false
        #endif
        return AppEnvironment(config: config, secrets: secrets, stateURL: support?.appendingPathComponent("state.json"),
                              cacheDirectory: caches, allowHTTP: allowHTTP)
    }
}

@MainActor
@Observable
public final class AppModel {
    public let config: AppConfig
    public let brand: Brand
    public let environment: AppEnvironment
    public let session: SessionManager
    @ObservationIgnored private let stateStore: JSONFileStore<AppState>
    @ObservationIgnored private let draftStore: JSONFileStore<[LocalDraft]>
    /// Drafts kept on the device (spec E1), all sites.
    public private(set) var drafts: [LocalDraft] = []
    /// Where uploads chosen for a draft wait until they are sent.
    public let uploadsDirectory: URL
    @ObservationIgnored private var services: [String: SiteServices] = [:]

    public private(set) var state: AppState
    public private(set) var capabilities: [String: SiteCapabilities] = [:]
    public private(set) var signedIn: Set<String> = []
    public var mode: AppMode = .reader
    /// A route from a deep link, waiting for the shell to show it.
    public var pendingRoute: Route?
    /// A message for the toast area (live region): sign-out after an expired session, a finished action.
    public var toast: String?
    public var isSigningIn = false
    /// A message the person has to read (an alert), such as a site without sign-in for apps.
    public var notice: Notice?
    /// Sites whose last sign-in found no sign-in for apps (Settings explains it next to the button).
    public private(set) var noAppSignIn: Set<String> = []

    public struct Notice: Identifiable, Equatable {
        public let id = UUID()
        public let title: String
        public let message: String
    }

    public init(environment: AppEnvironment) {
        self.environment = environment
        self.config = environment.config
        self.brand = Brand(config: environment.config)
        self.session = SessionManager(secrets: environment.secrets, config: environment.config, allowHTTP: environment.allowHTTP)
        self.stateStore = JSONFileStore(url: environment.stateURL)
        self.draftStore = JSONFileStore(url: environment.stateURL?.deletingLastPathComponent().appendingPathComponent("drafts.json"))
        self.uploadsDirectory = (environment.stateURL?.deletingLastPathComponent() ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("uploads", isDirectory: true)
        try? FileManager.default.createDirectory(at: uploadsDirectory, withIntermediateDirectories: true)
        var state = stateStore.load() ?? AppState()
        state.mergePresets(environment.config.presetSites(), allowUserSites: environment.config.sites.allowUserSites,
                           defaultSiteID: environment.config.sites.default)
        self.state = state
        stateStore.save(state)
        drafts = draftStore.load() ?? []
        signedIn = Set(state.sites.filter { environment.secrets.credential(forSite: $0.id) != nil }.map(\.id))
        if let current = state.currentSiteID, let last = state.lastMode[current] { mode = last }
        Task { [weak self] in
            await self?.session.onSignedOut { id in
                Task { @MainActor [weak self] in self?.handleSignedOut(siteID: id) }
            }
        }
    }

    // MARK: Sites

    public var currentSite: SiteDescriptor? {
        state.sites.first { $0.id == state.currentSiteID }
    }

    public var canAddSites: Bool { config.sites.allowUserSites }

    public func services(for site: SiteDescriptor) -> SiteServices {
        if let existing = services[site.id], existing.site == site { return existing }
        let cache = environment.cacheDirectory.map { ResponseCache(directory: $0.appendingPathComponent(site.id, isDirectory: true),
                                                                    limitBytes: state.offlineLimitMB * 1024 * 1024) }
        let reader: ContentReading
        #if DEBUG
        if let fixtures = environment.fixtureDirectory {
            reader = FixtureContentReader(directory: fixtures)
        } else {
            reader = LiveContentReader(site: site, session: session, cache: cache ?? ResponseCache(directory: nil),
                                       imageAliases: [config.media.thumbnailAlias, config.media.imageAlias, "original"])
        }
        #else
        reader = LiveContentReader(site: site, session: session, cache: cache ?? ResponseCache(directory: nil),
                                   imageAliases: [config.media.thumbnailAlias, config.media.imageAlias, "original"])
        #endif
        let built = SiteServices(site: site, reader: reader, graphQL: GraphQLClient(site: site, session: session),
                                 operations: OperationsClient(site: site, session: session), cache: cache)
        services[site.id] = built
        return built
    }

    public var currentServices: SiteServices? { currentSite.map(services(for:)) }

    public func selectSite(_ id: String) {
        guard state.sites.contains(where: { $0.id == id }) else { return }
        update { $0.currentSiteID = id }
        mode = state.lastMode[id] ?? .reader
        if !availableModes.contains(mode) { mode = .reader }
        Task { await refreshCapabilities() }
    }

    public func addSite(name: String, baseURL: URL) -> SiteDescriptor {
        let site = SiteDescriptor(id: state.uniqueSiteID(for: baseURL), name: name, baseURL: baseURL)
        update {
            $0.sites.append(site)
            $0.currentSiteID = site.id
        }
        mode = .reader
        Task { await refreshCapabilities() }
        return site
    }

    public func updateSite(_ site: SiteDescriptor) {
        update { state in
            if let i = state.sites.firstIndex(where: { $0.id == site.id }) { state.sites[i] = site }
        }
        services[site.id] = nil
    }

    public func removeSite(_ site: SiteDescriptor) {
        guard !site.isPreset || canAddSites else { return }
        Task {
            await session.signOut(site: site)
            await services[site.id]?.cache?.removeAll()
            services[site.id] = nil
        }
        signedIn.remove(site.id)
        update { state in
            state.sites.removeAll { $0.id == site.id }
            state.bookmarks.removeAll { $0.siteID == site.id }
            state.recentSearches[site.id] = nil
            if state.currentSiteID == site.id { state.currentSiteID = state.sites.first?.id }
        }
    }

    public func moveSites(from source: IndexSet, to destination: Int) {
        update { $0.sites.move(fromOffsets: source, toOffset: destination) }
    }

    // MARK: Modes and capabilities

    public var currentCapabilities: SiteCapabilities? {
        state.currentSiteID.flatMap { capabilities[$0] }
    }

    /// Modes this build implements; the others stay hidden until their screens exist (spec section 15: never a
    /// broken screen).
    public static let implementedModes: Set<AppMode> = [.reader, .editor, .admin]

    public var availableModes: [AppMode] {
        let fromSite = currentCapabilities?.availableModes(config: config.modes) ?? (config.modes.reader ? [.reader] : [])
        return fromSite.filter { Self.implementedModes.contains($0) }
    }

    public func setMode(_ mode: AppMode) {
        self.mode = mode
        if let id = state.currentSiteID { update { $0.lastMode[id] = mode } }
    }

    public func refreshCapabilities() async {
        guard let site = currentSite else { return }
        if environment.fixtureDirectory != nil { return }
        if let caps = try? await SiteCapabilities.discover(site: site, session: session, transport: session.httpTransport) {
            capabilities[site.id] = caps
            if let root = caps.rootNodeID, root != site.rootLocationID {
                var updated = site
                updated.rootLocationID = root
                updateSite(updated)
            }
            if !availableModes.contains(mode) { mode = .reader }
        }
    }

    // MARK: Sign-in

    public func isSignedIn(_ site: SiteDescriptor) -> Bool { signedIn.contains(site.id) }

    public func signIn(site: SiteDescriptor, using authenticator: WebAuthenticating) async {
        isSigningIn = true
        defer { isSigningIn = false }
        do {
            let attempt = try await session.beginSignIn(site: site)
            let callback = try await authenticator.authenticate(url: attempt.url, callbackScheme: config.app.urlScheme)
            try await session.completeSignIn(site: site, attempt: attempt, callback: callback)
            signedIn.insert(site.id)
            await services(for: site).cache?.removePrivate()
            await refreshCapabilities()
            toast = L10n.t("signin_done_toast", site.name)
        } catch WebAuthenticationError.cancelled {
            // the person closed the sheet: nothing to say
        } catch OAuthError.authorization(let code, _) where code == "access_denied" {
            toast = L10n.t("signin_denied_toast")
        } catch OAuthError.noClientConfigured {
            toast = L10n.t("signin_noclient_toast")
        } catch OAuthError.noAppSignIn {
            noAppSignIn.insert(site.id)
            notice = Notice(title: L10n.t("signin_unavailable_title"), message: L10n.t("signin_unavailable_message", site.name))
        } catch AppError.offline {
            toast = L10n.t("error_offline_message")
        } catch {
            toast = L10n.t("signin_failed_toast")
        }
    }

    public func signIn(site: SiteDescriptor, apiKey: String) async -> Bool {
        do {
            try await session.signIn(site: site, apiKey: apiKey)
            var updated = site
            updated.usesAPIKey = true
            updateSite(updated)
            signedIn.insert(site.id)
            await refreshCapabilities()
            return true
        } catch {
            return false
        }
    }

    public func signOut(site: SiteDescriptor) async {
        await session.signOut(site: site)
        signedIn.remove(site.id)
        if site.usesAPIKey {
            var updated = site
            updated.usesAPIKey = false
            updateSite(updated)
        }
        await services(for: site).cache?.removePrivate()
        capabilities[site.id] = nil
        mode = .reader
        await refreshCapabilities()
    }

    private func handleSignedOut(siteID: String) {
        signedIn.remove(siteID)
        capabilities[siteID] = nil
        if state.currentSiteID == siteID { mode = .reader }
        if let site = state.sites.first(where: { $0.id == siteID }) {
            toast = L10n.t("session_expired_toast", site.name)
            Task { await services(for: site).cache?.removePrivate() }
        }
    }

    // MARK: Bookmarks, searches, settings

    public func isBookmarked(_ item: ContentItem) -> Bool {
        guard let site = state.currentSiteID else { return false }
        return state.isBookmarked(site: site, location: item.locationID)
    }

    public func toggleBookmark(_ item: ContentItem) {
        guard let site = state.currentSiteID else { return }
        let bookmark = Bookmark(siteID: site, contentID: item.id, locationID: item.locationID, name: item.name,
                                classIdentifier: item.classIdentifier)
        let adding = !state.isBookmarked(site: site, location: item.locationID)
        update { $0.toggleBookmark(bookmark) }
        toast = adding ? L10n.t("content_bookmark_added_toast") : L10n.t("content_bookmark_removed_toast")
    }

    public var currentBookmarks: [Bookmark] {
        state.bookmarks.filter { $0.siteID == state.currentSiteID }
    }

    public func removeBookmarks(at offsets: IndexSet) {
        let list = currentBookmarks
        let ids = Set(offsets.map { list[$0].id })
        update { $0.bookmarks.removeAll { ids.contains($0.id) } }
    }

    public var recentSearches: [String] {
        state.currentSiteID.flatMap { state.recentSearches[$0] } ?? []
    }

    public func addRecentSearch(_ query: String) {
        guard let site = state.currentSiteID else { return }
        update { $0.addRecentSearch(query, site: site) }
    }

    public func clearRecentSearches() {
        guard let site = state.currentSiteID else { return }
        update { $0.recentSearches[site] = [] }
    }

    public var appearance: AppState.Appearance {
        get { state.appearance }
        set { update { $0.appearance = newValue } }
    }

    public var colorScheme: ColorScheme? {
        switch state.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    public var offlineLimitMB: Int {
        get { state.offlineLimitMB }
        set {
            let value = min(max(newValue, 50), 2048)
            update { $0.offlineLimitMB = value }
            for s in services.values { Task { await s.cache?.setLimit(value * 1024 * 1024) } }
        }
    }

    public func clearCache(keepPinned: Bool) async {
        guard let services = currentServices else { return }
        await services.cache?.removeAll(keepPinned: keepPinned)
        URLCache.shared.removeAllCachedResponses()
    }

    public func cacheSize() async -> Int {
        await currentServices?.cache?.totalBytes ?? 0
    }

    // MARK: Drafts (E1)

    public var currentDrafts: [LocalDraft] {
        drafts.filter { $0.siteID == state.currentSiteID }.sorted { $0.modified > $1.modified }
    }

    public func saveDraft(_ draft: LocalDraft) {
        var list = drafts
        if let i = list.firstIndex(where: { $0.id == draft.id }) { list[i] = draft } else { list.append(draft) }
        drafts = list
        draftStore.save(list)
    }

    public func removeDraft(_ id: UUID) {
        if let draft = drafts.first(where: { $0.id == id }) {
            for case .file(let upload?, _) in draft.values.values {
                try? FileManager.default.removeItem(atPath: upload.localPath)
            }
        }
        drafts.removeAll { $0.id == id }
        draftStore.save(drafts)
    }

    /// A draft that edits the published version of an object (route /edit/{id}/current): the one on the device, or a
    /// new one read from the site.
    public func draftForEditing(contentID: Int, language: String?) async -> UUID? {
        if let existing = currentDrafts.first(where: { $0.contentID == contentID && $0.serverVersion == nil && (language == nil || $0.language == language) }) {
            return existing.id
        }
        guard let services = currentServices,
              let content = try? await services.reader.content(contentID).value else {
            toast = L10n.t("error_notfound_message")
            return nil
        }
        var draft = LocalDraft(siteID: services.site.id, contentID: content.id, parentLocationID: content.location?.parentId,
                               classIdentifier: content.classIdentifier, className: content.className,
                               language: language ?? content.language, name: content.name)
        draft.isTranslation = language.map { !content.languages.contains($0) } ?? false
        saveDraft(draft)
        return draft.id
    }

    /// The editor of the current site may write (signed in, and Editor mode available).
    public var canEdit: Bool {
        availableModes.contains(.editor)
    }

    public func writer(for services: SiteServices) -> ContentWriter {
        ContentWriter(graphQL: services.graphQL, api: APIContext(site: services.site, session: session, transport: session.httpTransport),
                      capabilities: capabilities[services.site.id]?.editorial)
    }

    // MARK: Deep links

    public func open(_ url: URL) {
        guard let route = Route.parse(url, schemes: [config.nativeUrlScheme, config.app.urlScheme]) else { return }
        switch route {
        case .site(let id):
            selectSite(id)
        case .oauthCallback:
            break // handled by ASWebAuthenticationSession
        default:
            if let mode = route.mode, availableModes.contains(mode) { setMode(mode) }
            pendingRoute = route
        }
    }

    private func update(_ change: (inout AppState) -> Void) {
        var copy = state
        change(&copy)
        state = copy
        stateStore.save(copy)
    }
}
#endif
