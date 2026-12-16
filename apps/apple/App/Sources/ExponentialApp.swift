// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import ExpCore
import ExpUI

@main
struct ExponentialApp: App {
    @State private var model: AppModel
    private let authenticator = SystemWebAuthenticator()

    init() {
        _model = State(initialValue: AppModel(environment: Self.makeEnvironment()))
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
            SidebarCommands()
            ToolbarCommands()
            CommandGroup(replacing: .help) {
                if let url = model.config.app.supportUrl.flatMap(URL.init(string:)) {
                    Link(L10n.t("settings_support_link"), destination: url)
                }
            }
        }
        #endif

        #if os(macOS)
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
