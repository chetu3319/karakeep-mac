import KarakeepKit
import SwiftUI

/// Network-free sessions for previews.
struct PreviewAPI: KarakeepAPI {
    var result: Result<User, KarakeepError>
    var bookmarks: [Bookmark] = PreviewBookmarks.all
    var libraryError: KarakeepError?

    func assetData(id: String) async throws(KarakeepError) -> Data { throw .server(status: 404) }

    func me() async throws(KarakeepError) -> User {
        switch result {
        case .success(let user): return user
        case .failure(let error): throw error
        }
    }

    func stats() async throws(KarakeepError) -> UserStats {
        if let libraryError { throw libraryError }
        return UserStats(numBookmarks: bookmarks.count, numFavorites: 0, numArchived: 0,
                         numTags: PreviewSidebar.tags.count, numLists: PreviewSidebar.lists.count, numHighlights: 0)
    }

    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        if let libraryError { throw libraryError }
        return Page(items: bookmarks, nextCursor: nil)
    }

    func lists() async throws(KarakeepError) -> [BookmarkList] {
        if let libraryError { throw libraryError }
        return PreviewSidebar.lists
    }

    func tags() async throws(KarakeepError) -> [Tag] {
        if let libraryError { throw libraryError }
        return PreviewSidebar.tags
    }

    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        if let libraryError { throw libraryError }
        return Page(items: bookmarks, nextCursor: nil)
    }

    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        if let libraryError { throw libraryError }
        return Page(items: bookmarks, nextCursor: nil)
    }
}

/// Invented bookmarks: a link, a text note and a PDF.
enum PreviewBookmarks {
    static let link = Bookmark(
        id: "b1", createdAt: .now, title: "Notes on a quieter interface",
        content: .link(LinkContent(url: URL(string: "https://www.example.com/essays/quiet?ref=1")!)))
    static let note = Bookmark(
        id: "b2", createdAt: .now,
        content: .text(TextContent(text: "Ask about the reading list export\nand the shelf order")))
    static let pdf = Bookmark(
        id: "b3", createdAt: .now,
        content: .asset(AssetContent(assetType: "pdf", assetId: "a1", fileName: "field-guide-to-paper.pdf")))
    static let all = [link, note, pdf]
}

/// Invented lists (nested, one without an emoji) and tags.
enum PreviewSidebar {
    static let lists = [
        BookmarkList(id: "l1", name: "Reading", icon: "📚"),
        BookmarkList(id: "l2", name: "Typography", icon: "🔤", parentId: "l1"),
        BookmarkList(id: "l3", name: "Letterpress and other slow ways to print", icon: "🗄️", parentId: "l2"),
        BookmarkList(id: "l4", name: "Workshop", icon: "book"),
    ]
    static let tags = [
        Tag(id: "t1", name: "design", numBookmarks: 24),
        Tag(id: "t2", name: "paper", numBookmarks: 11),
        Tag(id: "t3", name: "tools", numBookmarks: 11),
        Tag(id: "t4", name: "gardening", numBookmarks: 2),
    ]
}

@MainActor
enum PreviewSession {
    static let user = User(id: "od9g41x", name: "Chaitanya Shah", email: "chait@example.com")
    static let address = "https://karakeep.example.ts.net"

    static func make(signedIn: Bool = false, error: KarakeepError? = nil) -> Session {
        let defaults = UserDefaults(suiteName: "karakeep.preview")!
        defaults.removePersistentDomain(forName: "karakeep.preview")
        let store = InMemoryCredentialStore()
        let result: Result<User, KarakeepError> = error.map { .failure($0) } ?? .success(user)
        if signedIn || error != nil, let parsed = try? ServerAddress.parse(address) {
            try? store.save(key: "preview", for: parsed)
            defaults.set(parsed.string, forKey: "serverAddress")
        }
        return Session(store: store, defaults: defaults, makeClient: { _, _ in PreviewAPI(result: result) })
    }
}

extension PreviewSession {
    /// A signed-in session whose library calls fail with `error`, or succeed with the invented bookmarks.
    static func makeLibrary(error: KarakeepError? = nil) -> Library {
        Library(client: PreviewAPI(result: .success(user), libraryError: error))
    }
}

/// Builds a preview library and loads it from the stub.
struct Loaded<Content: View>: View {
    @State private var library: Library
    private let content: (Library) -> Content

    init(error: KarakeepError? = nil, @ViewBuilder content: @escaping (Library) -> Content) {
        _library = State(initialValue: PreviewSession.makeLibrary(error: error))
        self.content = content
    }

    var body: some View {
        content(library).task { await library.load() }
    }
}
