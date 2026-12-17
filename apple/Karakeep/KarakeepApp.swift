import KarakeepKit
import SwiftUI

@main
struct KarakeepApp: App {
    @State private var session = Session(store: KeychainCredentialStore())

    var body: some Scene {
        Window("Karakeep", id: "main") {
            RootView()
                .environment(session)
                .task { await session.restore() }
        }
        .defaultSize(width: 960, height: 660)

        Settings {
            SettingsView()
                .environment(session)
        }
    }
}
