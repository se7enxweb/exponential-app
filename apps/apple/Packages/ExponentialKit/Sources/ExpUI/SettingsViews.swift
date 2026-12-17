// SPDX-License-Identifier: GPL-2.0-or-later

#if canImport(SwiftUI)
import SwiftUI
import ExpCore

// MARK: - S1 Settings

public struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var addingSite = false
    @State private var cacheBytes = 0
    @State private var confirmClear = false
    @State private var apiKeySite: SiteDescriptor?
    let authenticator: WebAuthenticating

    public init(authenticator: WebAuthenticating) {
        self.authenticator = authenticator
    }

    public var body: some View {
        @Bindable var model = model
        Form {
            Section(L10n.t("settings_sites_heading")) {
                ForEach(model.state.sites) { site in
                    SiteRow(site: site, isCurrent: site.id == model.state.currentSiteID, isSignedIn: model.isSignedIn(site))
                        .contentShape(Rectangle())
                        .onTapGesture { model.selectSite(site.id) }
                        .accessibilityIdentifier("settings.site.\(site.id)")
                        .accessibilityAddTraits(site.id == model.state.currentSiteID ? [.isSelected, .isButton] : .isButton)
                        .swipeActions {
                            if !site.isPreset || model.canAddSites {
                                Button(role: .destructive) { model.removeSite(site) } label: {
                                    Label(L10n.t("settings_site_remove_action"), systemImage: "trash")
                                }
                            }
                        }
                        .contextMenu {
                            if !site.isPreset || model.canAddSites {
                                Button(role: .destructive) { model.removeSite(site) } label: {
                                    Label(L10n.t("settings_site_remove_action"), systemImage: "trash")
                                }
                            }
                        }
                }
                .onMove { model.moveSites(from: $0, to: $1) }
                if model.canAddSites {
                    Button {
                        addingSite = true
                    } label: {
                        Label(L10n.t("settings_site_add_action"), systemImage: "plus.circle")
                    }
                    .accessibilityIdentifier("settings.addSite")
                }
            }

            if let site = model.currentSite {
                Section(L10n.t("settings_account_heading")) {
                    if model.isSignedIn(site) {
                        if let user = model.currentCapabilities?.user, !user.anonymous {
                            LabeledContent(L10n.t("settings_signed_in_as_label"), value: user.name)
                        }
                        Button(role: .destructive) {
                            Task { await model.signOut(site: site) }
                        } label: {
                            Label(L10n.t("settings_signout_action"), systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } else {
                        Button {
                            Task { await model.signIn(site: site, using: authenticator) }
                        } label: {
                            Label(L10n.t("settings_signin_action", site.name), systemImage: "person.crop.circle.badge.checkmark")
                        }
                        .disabled(model.isSigningIn || site.clientID == nil)
                        .accessibilityIdentifier("settings.signIn")
                        if model.noAppSignIn.contains(site.id) {
                            Label(L10n.t("signin_unavailable_message", site.name), systemImage: "info.circle")
                                .font(.footnote)
                                .foregroundStyle(Tokens.textSecondary)
                                .accessibilityIdentifier("settings.noAppSignIn")
                        }
                        Button {
                            apiKeySite = site
                        } label: {
                            Label(L10n.t("settings_apikey_action"), systemImage: "key")
                        }
                    }
                }
            }

            Section(L10n.t("settings_appearance_heading")) {
                Picker(L10n.t("settings_appearance_label"), selection: $model.appearance) {
                    Text(L10n.t("settings_appearance_system")).tag(AppState.Appearance.system)
                    Text(L10n.t("settings_appearance_light")).tag(AppState.Appearance.light)
                    Text(L10n.t("settings_appearance_dark")).tag(AppState.Appearance.dark)
                }
                Text(L10n.t("settings_textsize_note"))
                    .font(.footnote)
                    .foregroundStyle(Tokens.textSecondary)
            }

            if model.config.features.offline {
                Section(L10n.t("settings_offline_heading")) {
                    LabeledContent(L10n.t("settings_offline_used_label"),
                                   value: ByteCountFormatter.string(fromByteCount: Int64(cacheBytes), countStyle: .file))
                    Stepper(value: $model.offlineLimitMB, in: 50...2048, step: 50) {
                        LabeledContent(L10n.t("settings_offline_limit_label"),
                                       value: ByteCountFormatter.string(fromByteCount: Int64(model.offlineLimitMB) * 1024 * 1024, countStyle: .file))
                    }
                    Button(L10n.t("settings_offline_clear_action"), role: .destructive) { confirmClear = true }
                        .confirmationDialog(L10n.t("settings_offline_clear_confirm"), isPresented: $confirmClear, titleVisibility: .visible) {
                            Button(L10n.t("settings_offline_clear_keep_pinned"), role: .destructive) {
                                Task { await model.clearCache(keepPinned: true); cacheBytes = await model.cacheSize() }
                            }
                            Button(L10n.t("settings_offline_clear_all"), role: .destructive) {
                                Task { await model.clearCache(keepPinned: false); cacheBytes = await model.cacheSize() }
                            }
                        }
                }
            }

            DocumentationSection(links: HelpLinks(config: model.config), titleKey: "settings_help_heading")

            Section(L10n.t("settings_about_heading")) {
                NavigationLink {
                    AboutView(config: model.config)
                } label: {
                    Label(L10n.t("settings_about_link", model.config.app.name), systemImage: "info.circle")
                }
                .accessibilityIdentifier("settings.about")
                LabeledContent(L10n.t("settings_version_label"), value: AboutInfo.versionString)
                if let url = model.config.app.sourceUrl.flatMap(URL.init(string:)) {
                    Link(destination: url) { Label(L10n.t("settings_source_link"), systemImage: "chevron.left.forwardslash.chevron.right") }
                }
                if let url = model.config.app.privacyUrl.flatMap(URL.init(string:)) {
                    Link(destination: url) { Label(L10n.t("settings_privacy_link"), systemImage: "hand.raised") }
                }
                if let url = model.config.app.supportUrl.flatMap(URL.init(string:)) {
                    Link(destination: url) { Label(L10n.t("settings_support_link"), systemImage: "questionmark.circle") }
                }
                NavigationLink {
                    LicensesView()
                } label: {
                    Label(L10n.t("settings_licenses_link"), systemImage: "doc.plaintext")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L10n.t("settings_title"))
        .task { cacheBytes = await model.cacheSize() }
        .sheet(isPresented: $addingSite) { AddSiteView() }
        .sheet(item: $apiKeySite) { site in APIKeySheet(site: site) }
    }
}

struct SiteRow: View {
    let site: SiteDescriptor
    let isCurrent: Bool
    let isSignedIn: Bool
    @Environment(\.brand) private var brand

    var body: some View {
        HStack(spacing: Tokens.Space.md) {
            SiteBadge(name: site.name)
            VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                Text(site.name).font(.headline)
                Text(site.baseURL.host ?? site.baseURL.absoluteString).font(.subheadline).foregroundStyle(Tokens.textSecondary)
            }
            Spacer()
            if isSignedIn {
                Image(systemName: "person.crop.circle.fill.badge.checkmark")
                    .foregroundStyle(Tokens.success)
                    .accessibilityLabel(L10n.t("settings_site_signed_in_label"))
            }
            if isCurrent {
                Image(systemName: "checkmark").foregroundStyle(brand.accent).accessibilityHidden(true)
            }
        }
        .frame(minHeight: Tokens.Size.touchTarget)
        .accessibilityElement(children: .combine)
    }
}

/// The initials of a site on the brand colour: the site avatar of the switcher (spec 3.1).
struct SiteBadge: View {
    let name: String
    @Environment(\.brand) private var brand

    var initials: String {
        let words = name.split(separator: " ").prefix(2)
        return words.compactMap { $0.first.map(String.init) }.joined().uppercased()
    }

    var body: some View {
        Text(initials.isEmpty ? "E" : initials)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(brand.onPrimary)
            .frame(width: 32, height: 32)
            .background(brand.primary, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
            .accessibilityHidden(true)
    }
}

enum AboutInfo {
    static var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "\(version) (\(build))"
    }
}

/// The licenses of the app and of everything it ships (spec S1).
struct LicensesView: View {
    var body: some View {
        List {
            Section {
                licence("Exponential App", "GPL-2.0-or-later", "https://github.com/se7enxweb/exponential-app")
                licence("exponentialcms-client-swift", "MIT OR LGPL-2.1-or-later OR GPL-2.0-or-later", "https://github.com/se7enxweb/exponentialcms-client-swift")
            } footer: {
                Text(L10n.t("licenses_footer"))
            }
        }
        .navigationTitle(L10n.t("settings_licenses_link"))
    }

    private func licence(_ name: String, _ spdx: String, _ url: String) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
            Text(name).font(.headline)
            Text(spdx).font(.subheadline.monospaced()).foregroundStyle(Tokens.textSecondary)
            if let link = URL(string: url) { Link(url, destination: link).font(.footnote) }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Adding a site (spec section 7)

public struct AddSiteView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var name = ""
    @State private var checking = false
    @State private var result: SiteProbeResult?
    @State private var checkedURL: URL?
    @FocusState private var focused: Bool
    private let initialAddress: String

    /// `initialAddress`: from the add-site link of a site (route /add-site?url=); it is checked at once.
    public init(initialAddress: String = "") {
        self.initialAddress = initialAddress
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.t("addsite_address_placeholder"), text: $address)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                        .focused($focused)
                        .onSubmit { Task { await check() } }
                        .accessibilityIdentifier("addsite.address")
                } footer: {
                    Text(L10n.t("addsite_address_footer"))
                }
                if case .ok(_, let kernel, let siteaccess)? = result {
                    Section {
                        TextField(L10n.t("addsite_name_placeholder"), text: $name)
                        LabeledContent(L10n.t("addsite_kernel_label"), value: kernel)
                        LabeledContent(L10n.t("addsite_siteaccess_label"), value: siteaccess)
                    }
                } else if let result {
                    Section {
                        Label(message(for: result), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Tokens.danger)
                            .accessibilityIdentifier("addsite.error")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(L10n.t("addsite_title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common_cancel_button")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if case .ok? = result, let url = checkedURL {
                        Button(L10n.t("addsite_add_button")) {
                            _ = model.addSite(name: name.isEmpty ? (url.host ?? url.absoluteString) : name, baseURL: url)
                            dismiss()
                        }
                        .accessibilityIdentifier("addsite.confirm")
                    } else {
                        Button(L10n.t("addsite_check_button")) { Task { await check() } }
                            .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || checking)
                            .accessibilityIdentifier("addsite.check")
                    }
                }
            }
            .overlay { if checking { ProgressView() } }
            .onChange(of: address) { result = nil }
            .onAppear {
                if !initialAddress.isEmpty && address.isEmpty {
                    address = initialAddress
                    Task { await check() }
                } else {
                    focused = true
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 300)
        #endif
    }

    private func check() async {
        checking = true
        defer { checking = false }
        let (probe, url) = await SiteProbe().probe(address, allowHTTP: model.environment.allowHTTP)
        result = probe
        checkedURL = url
        if case .ok = probe, let url {
            name = await siteName(url) ?? (url.host ?? "")
        }
    }

    /// The name of the root content, as spec section 7 asks for the confirmation.
    private func siteName(_ url: URL) async -> String? {
        let site = SiteDescriptor(id: "probe", name: "", baseURL: url, clientID: nil)
        let reader = LiveContentReader(site: site, session: model.session, cache: ResponseCache(directory: nil))
        return try? await reader.resolve(path: "/").value.name
    }

    private func message(for result: SiteProbeResult) -> String {
        switch result {
        case .ok: return ""
        case .unreachable: return L10n.t("addsite_unreachable_error")
        case .notExponential: return L10n.t("addsite_notexponential_error")
        case .apiDisabled: return L10n.t("addsite_disabled_error")
        case .tooOld: return L10n.t("addsite_tooold_error")
        case .invalidAddress: return L10n.t("addsite_invalid_error")
        }
    }
}

struct APIKeySheet: View {
    let site: SiteDescriptor
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(L10n.t("apikey_field_placeholder"), text: $key)
                        .autocorrectionDisabled()
                } footer: {
                    Text(L10n.t("apikey_footer"))
                }
                if failed {
                    Text(L10n.t("apikey_failed_error")).foregroundStyle(Tokens.danger)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(L10n.t("apikey_title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.t("common_cancel_button")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("apikey_save_button")) {
                        Task {
                            if await model.signIn(site: site, apiKey: key) { dismiss() } else { failed = true }
                        }
                    }
                    .disabled(!key.hasPrefix("expk_"))
                }
            }
        }
    }
}
#endif
