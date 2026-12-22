import KarakeepKit
import SwiftUI

@main
struct KarakeepApp: App {
    @State private var session = Session(store: KeychainCredentialStore())

    /// The hosted tests run inside this app; they must not sign in to the saved server.
    static let isHostingTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    var body: some Scene {
        Window("Karakeep", id: "main") {
            RootView()
                .environment(session)
                .task {
                    if !Self.isHostingTests { await session.restore() }
                }
        }
        .defaultSize(width: 960, height: 660)

        Settings {
            SettingsView()
                .environment(session)
        }
    }
}
