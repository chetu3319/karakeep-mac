import KarakeepKit
import SwiftUI

@main
struct KarakeepApp: App {
    @State private var session = Session(store: KeychainCredentialStore())

    /// The hosted tests run inside this app; they must not sign in to the saved server.
    static let isHostingTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// Contacts the sites of bookmarked links, so never while testing.
    static let linkDetails: (any LinkDetailsProviding)? = isHostingTests ? nil : LinkDetailsService()

    /// Papers' details and files. Saves them in Karakeep too, so never while testing.
    static let arxiv: (any ArxivProviding)? = isHostingTests ? nil : ArxivService()

    var body: some Scene {
        Window("Karakeep", id: "main") {
            RootView()
                .environment(session)
                .environment(\.linkDetails, Self.linkDetails)
                .task {
                    if !Self.isHostingTests { await session.restore() }
                }
        }
        .defaultSize(width: 960, height: 660)
        .commands {
            AddLinkCommands()
            WebCommands()
            HighlightCommands()
        }

        Settings {
            SettingsView()
                .environment(session)
        }
    }
}
