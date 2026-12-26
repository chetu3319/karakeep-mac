import Foundation
import Testing
@testable import KarakeepKit

private func quoted(_ id: String, on bookmark: String = "b1") -> QuotedHighlight {
    QuotedHighlight(highlight: Highlight(id: id, bookmarkId: bookmark, startOffset: 0, endOffset: 1, text: id), bookmarkTitle: bookmark)
}

private final class Server: KarakeepAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var _pages: [String: Page<QuotedHighlight>] = [:]
    private var _error: KarakeepError?
    private var _beforeReply: (@MainActor @Sendable () async -> Void)?
    private var _asked: [String] = []

    /// The first page is under "".
    func set(_ pages: [String: Page<QuotedHighlight>]) { lock.withLock { _pages = pages } }
    func fail(_ error: KarakeepError?) { lock.withLock { _error = error } }
    /// Runs once, after the server has read its list and before it answers.
    func beforeNextReply(_ work: @escaping @MainActor @Sendable () async -> Void) { lock.withLock { _beforeReply = work } }
    var asked: [String] { lock.withLock { _asked } }

    func highlights(cursor: String?, limit: Int) async throws(KarakeepError) -> Page<QuotedHighlight> {
        let (page, error, work) = lock.withLock { (_pages[cursor ?? ""], _error, _beforeReply.take()) }
        await work?()
        if let error { throw error }
        return page ?? Page(items: [], nextCursor: nil)
    }
    func bookmark(id: String) async throws(KarakeepError) -> Bookmark {
        let (error, work) = lock.withLock { () -> (KarakeepError?, (@MainActor @Sendable () async -> Void)?) in
            _asked.append(id)
            return (_error, _beforeReply.take())
        }
        await work?()
        if let error { throw error }
        return Bookmark(id: id, createdAt: .now, title: id, content: .link(LinkContent(url: URL(string: "https://example.org/\(id)")!)))
    }

    func me() async throws(KarakeepError) -> User { User(id: "u") }
    func stats() async throws(KarakeepError) -> UserStats {
        UserStats(numBookmarks: 2, numFavorites: 0, numArchived: 0, numTags: 0, numLists: 0, numHighlights: 7)
    }
    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: [], nextCursor: nil)
    }
    func lists() async throws(KarakeepError) -> [BookmarkList] { [] }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { [] }
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> { Page(items: [], nextCursor: nil) }
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> { Page(items: [], nextCursor: nil) }
    func assetData(id: String) async throws(KarakeepError) -> Data { Data() }
    func pdfData(id: String) async throws(KarakeepError) -> Data { Data() }
    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] { [] }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight {
        Highlight(id: "new", bookmarkId: new.bookmarkId, startOffset: 0, endOffset: 1, text: new.text)
    }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        Highlight(id: id, bookmarkId: "b1", startOffset: 0, endOffset: 1, color: change.color ?? .yellow, text: id)
    }
    func deleteHighlight(id: String) async throws(KarakeepError) {}
    func deleteBookmark(id: String) async throws(KarakeepError) {}
}

@MainActor private func listing(_ server: Server) async -> Library {
    let library = Library(client: server)
    library.selection = .highlights
    await library.load()
    return library
}

@MainActor @Suite struct AllHighlightsTests {
    private let first = Page(items: [quoted("h1"), quoted("h2", on: "b2")], nextCursor: "c")

    @Test func comesInPagesAndAReloadKeepsThoseBelow() async {
        let server = Server()
        server.set(["": first, "c": Page(items: [quoted("h2", on: "b2"), quoted("h3")], nextCursor: nil)])
        let library = await listing(server)
        let all = library.allHighlights
        #expect(library.title == "Highlights" && library.count == 7)
        #expect(all.items.map(\.id) == ["h1", "h2"] && all.hasMore)
        await all.loadMore()
        #expect(all.items.map(\.id) == ["h1", "h2", "h3"] && !all.hasMore)
        server.set(["": Page(items: [quoted("h0"), quoted("h1")], nextCursor: "d")])
        await library.load()
        #expect(all.items.map(\.id) == ["h0", "h1", "h2", "h3"])
    }

    @Test func failuresKeepWhatThereIs() async {
        let server = Server()
        server.set(["": first])
        let library = await listing(server)
        server.fail(.unreachable)
        await library.allHighlights.loadMore()
        #expect(library.allHighlights.more == .failed(.unreachable))
        await library.allHighlights.load()
        #expect(library.allHighlights.phase == .failed(.unreachable) && library.allHighlights.items.count == 2)
    }

    @Test func followsWhatIsDoneToHighlights() async throws {
        let server = Server()
        server.set(["": first])
        let library = await listing(server)
        await library.open(quoted("h1"))
        _ = try await library.createHighlight(NewHighlight(bookmarkId: "b1", startOffset: 0, endOffset: 1, color: .blue, text: "x", note: nil))
        #expect(library.allHighlights.items.map(\.id) == ["new", "h1", "h2"])
        #expect(library.allHighlights.items[0].source == "b1" && library.count == 8)
        _ = try await library.updateHighlight(id: "h1", HighlightChange(color: .red))
        #expect(library.allHighlights.items[1].highlight.color == .red)
        try await library.deleteHighlight(id: "h1")
        #expect(library.allHighlights.items.map(\.id) == ["new", "h2"] && library.count == 7 && library.selectedHighlight == nil)
    }

    /// The server answers with a list from before the delete.
    @Test func aListAskedForBeforeAChangeIsAskedForAgain() async throws {
        let server = Server()
        server.set(["": first])
        let library = await listing(server)
        server.beforeNextReply {
            try? await library.deleteHighlight(id: "h1")
            server.set(["": Page(items: [quoted("h2", on: "b2")], nextCursor: nil)])
        }
        await library.allHighlights.load()
        #expect(library.allHighlights.items.map(\.id) == ["h2"])
    }

    @Test func aDeletedBookmarkTakesItsHighlights() async throws {
        let server = Server()
        server.set(["": first])
        let library = await listing(server)
        await library.open(quoted("h1"))
        server.set(["": Page(items: [quoted("h2", on: "b2")], nextCursor: nil)])
        await library.delete(try #require(library.selectedBookmark))
        #expect(library.allHighlights.items.map(\.id) == ["h2"] && library.selectedHighlight == nil)
    }

    @Test func openingGoesToThePlaceOnce() async {
        let server = Server()
        server.set(["": first])
        let library = await listing(server)
        await library.open(quoted("h1"))
        #expect(library.selectedBookmark?.id == "b1" && library.selectedHighlight?.id == "h1")
        #expect(library.takeJump(in: "b2") == nil)
        #expect(library.takeJump(in: "b1") == "h1")
        #expect(library.takeJump(in: "b1") == nil)
        // The same bookmark is not asked for again, and a reload leaves it open.
        await library.open(quoted("h3"))
        await library.load()
        #expect(library.jump?.highlightID == "h3" && server.asked == ["b1"] && library.selectedBookmark?.id == "b1")
        library.selection = .all
        #expect(library.selectedHighlight == nil && library.jump == nil && library.selectedBookmark == nil)
    }

    @Test func theLastOneChosenOpens() async {
        let server = Server()
        let library = await listing(server)
        server.beforeNextReply { await library.open(quoted("h2", on: "b2")) }
        await library.open(quoted("h1"))
        #expect(library.selectedBookmark?.id == "b2" && library.selectedHighlight?.id == "h2" && library.jump?.highlightID == "h2")
    }

    @Test func aBookmarkThatCannotBeOpenedIsSaid() async {
        let server = Server()
        let library = await listing(server)
        server.fail(.unreachable)
        await library.open(quoted("h1"))
        #expect(library.selectedHighlight == nil && library.selectedBookmark == nil)
        #expect(library.actionFailure?.heading == "“b1” couldn't be opened.")
    }
}

extension ClientTests {
    @Test func allHighlightsComeWithTheirBookmark() async throws {
        StubURLProtocol.setHandler { request in
            stubResponse(request.url!, body: Data("""
                {"highlights":[
                  {"id":"h","bookmarkId":"b","startOffset":1,"endOffset":4,"color":"green","text":"abc","note":null,"userId":"u",
                   "createdAt":"2026-03-01T10:00:00.000Z","bookmark":{"title":"A title","url":"https://example.org/x"}},
                  {"id":"i","bookmarkId":"c","startOffset":1,"endOffset":4,"color":"red","text":null,"note":"n",
                   "createdAt":"2026-03-01T10:00:00.000Z","bookmark":{"title":null,"url":"https://example.org/y"}},
                  {"id":"j","bookmarkId":"d","startOffset":1,"endOffset":4,"color":"red","text":null,"note":"n",
                   "createdAt":"2026-03-01T10:00:00.000Z"}],
                 "nextCursor":"next"}
                """.utf8))
        }
        let client = KarakeepClient(address: try ServerAddress.parse("https://h"), apiKey: "k", session: .stubbed())
        let page = try await client.highlights(cursor: "c 1", limit: 50)
        #expect(page.items.map(\.source) == ["A title", "example.org", "Untitled"] && page.nextCursor == "next")
        #expect(page.items[0].highlight.color == .green && page.items[0].highlight.createdAt != nil)
        let url = try #require(StubURLProtocol.requests.first?.url)
        #expect(url.path() == "/api/v1/highlights" && url.query()?.contains("limit=50") == true && url.query()?.contains("cursor=c%201") == true)
    }
}
