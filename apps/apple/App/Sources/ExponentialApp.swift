// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import ExpCore
import ExpUI

@main
struct ExponentialApp: App {
    @State private var model: AppModel
    private let authenticator = SystemWebAuthenticator()

    init() {
        let model = AppModel(environment: Self.makeEnvironment())
        #if DEBUG
        // UI tests hand a deep link over at launch (-open-url <url>), the way onOpenURL delivers one.
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "-open-url"), i + 1 < arguments.count, let url = URL(string: arguments[i + 1]) {
            model.open(url)
        }
        #endif
        _model = State(initialValue: model)
    }

    /// The live environment; a debug build started by a UI test (argument -ui-testing) gets a fresh state folder,
    /// memory-only secrets and the recorded answers copied into the bundle, so it never reaches a network.
    static func makeEnvironment() -> AppEnvironment {
        let config = AppConfig.load()
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-ui-testing") {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ui-testing-\(UUID().uuidString)")
            var testConfig = config
            if arguments.contains("-no-sites") {
                testConfig.sites.list = []
            }
            return AppEnvironment(config: testConfig, secrets: InMemorySecretStore(),
                                  stateURL: folder.appendingPathComponent("state.json"),
                                  cacheDirectory: nil,
                                  fixtureDirectory: Bundle.main.url(forResource: "UITestFixtures", withExtension: nil),
                                  allowHTTP: true)
        }
        #endif
        return .live(config: config)
    }

    var body: some Scene {
        WindowGroup {
            RootView(authenticator: authenticator)
                .environment(model)
                #if os(macOS)
                .frame(minWidth: 760, minHeight: 520)
                #endif
        }
        #if os(macOS)
        .commands {
            AboutCommand(appName: model.config.app.name)
            SidebarCommands()
            ToolbarCommands()
            HelpCommands(config: model.config)
        }
        #endif

        #if os(macOS)
        // S2 About: the standard About item of the application menu opens this window, not the default panel.
        Window(L10n.t("about_title"), id: "about") {
            NavigationStack {
                AboutView(config: model.config)
            }
            .environment(\.brand, model.brand)
            .tint(model.brand.accent)
            .frame(minWidth: 520, idealWidth: 560, minHeight: 600, idealHeight: 720)
        }
        .windowResizability(.contentMinSize)

        Settings {
            NavigationStack {
                SettingsView(authenticator: authenticator)
            }
            .environment(model)
            .environment(\.brand, model.brand)
            .frame(width: 520, height: 620)
        }
        #endif
    }
}

#if os(macOS)
/// The Help menu: "<app> Documentation" (⌘?) opens doc.exponential.earth, then the guides and support.
struct HelpCommands: Commands {
    let config: AppConfig
    @Environment(\.openURL) private var openURL

    var body: some Commands {
        let links = HelpLinks(config: config)
        CommandGroup(replacing: .help) {
            Button(L10n.t("help_docs_menu_item", config.app.name)) {
                if let url = URL(string: links.documentation.url) { openURL(url) }
            }
            .keyboardShortcut("?", modifiers: .command)
            Divider()
            ForEach(links.guides + links.tryOnline) { item in
                Button(L10n.t(item.key)) { if let url = URL(string: item.url) { openURL(url) } }
            }
            if let url = config.app.supportUrl.flatMap(URL.init(string:)) {
                Divider()
                Button(L10n.t("settings_support_link")) { openURL(url) }
            }
        }
    }
}

/// Replaces the standard "About <app>" item with one that opens the S2 About window.
struct AboutCommand: Commands {
    let appName: String
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(L10n.t("settings_about_link", appName)) { openWindow(id: "about") }
        }
    }
}
#endif
