import KarakeepKit
import SwiftUI

@main
struct KarakeepApp: App {
    @State private var session = Self.makeSession()

    /// A debug build started with `-sampleLibrary` shows the invented preview bookmarks and contacts nothing.
    /// `-sampleCount 130` adds plain ones up to that many, and
    /// `-sampleDelay 300` makes the stand-in server take that many milliseconds. Before either, write `-sampleLibrary YES`: the Mac
    /// takes a number left over for a file to open, and shows no window.
    nonisolated static let usesSampleLibrary: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-sampleLibrary")
        #else
        false
        #endif
    }()

    /// The sample one is signed in to the preview stub, and leaves the Keychain alone.
    private static func makeSession() -> Session {
        #if DEBUG
        if usesSampleLibrary {
            let count = UserDefaults.standard.integer(forKey: "sampleCount")
            let delay = Duration.milliseconds(UserDefaults.standard.integer(forKey: "sampleDelay"))
            return PreviewSession.make(signedIn: true, bookmarks: PreviewBookmarks.many(count), delay: delay)
        }
        #endif
        // The hosted tests must not open the saved library.
        if isHostingTests { return Session(store: InMemoryCredentialStore()) }
        return Session(store: store, makeClient: { KarakeepClient(address: $0, apiKey: $1, files: pdfs) })
    }

    private static let store = KeychainCredentialStore.shared(extensions: Bundle.main.builtInPlugInsURL)

    /// The PDFs read here, so that each is fetched only once.
    nonisolated static let pdfs = PDFStore(folder: isHostingTests || usesSampleLibrary ? nil
        : .cachesDirectory.appending(path: "PDFs", directoryHint: .isDirectory))

    private static var webSource: WebSource {
        #if DEBUG
        if usesSampleLibrary { return .sample }
        #endif
        return .live
    }

    /// The hosted tests run inside this app; they must not sign in to the saved server.
    nonisolated static let isHostingTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// Contacts the sites of bookmarked links, so never while testing.
    static let linkDetails: (any LinkDetailsProviding)? = isHostingTests || usesSampleLibrary ? nil : LinkDetailsService()

    /// Papers' details and files. Saves them in Karakeep too, so never while testing.
    static let arxiv: (any ArxivProviding)? = isHostingTests || usesSampleLibrary ? nil : ArxivService()

    /// The list's small pictures, so that they are fetched only once.
    private static let thumbnailFolder: URL? = isHostingTests || usesSampleLibrary ? nil
        : .cachesDirectory.appending(path: "Thumbnails", directoryHint: .isDirectory)

    var body: some Scene {
        #if os(macOS)
        Window("Karakeep", id: "main") { root }
            .defaultSize(width: 960, height: 660)
            .commands {
                AddBookmarkCommands()
                SearchCommands()
                BookmarkCommands()
                WebCommands()
                ExpandCommands()
                HighlightCommands()
            }

        Settings {
            SettingsView()
                .environment(session)
        }
        #else
        WindowGroup { root }
            .commands {
                AddBookmarkCommands()
                SearchCommands()
                BookmarkCommands()
                WebCommands()
                ExpandCommands()
                HighlightCommands()
            }
        #endif
    }

    private var root: some View {
        RootView()
            .environment(session)
            .environment(\.linkDetails, Self.linkDetails)
            .environment(\.webSource, Self.webSource)
            .environment(\.thumbnailFolder, Self.thumbnailFolder)
            .task {
                if Self.isHostingTests { return }
                if !Self.usesSampleLibrary { Self.store.shareSavedKeys() }
                await session.restore()
            }
    }
}
