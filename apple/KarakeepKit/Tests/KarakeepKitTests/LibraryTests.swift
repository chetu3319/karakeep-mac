import Foundation
import Testing
@testable import KarakeepKit

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

private func bookmark(_ id: String, title: String? = nil, content: BookmarkContent? = nil) -> Bookmark {
    Bookmark(id: id, createdAt: Date(timeIntervalSince1970: 0), title: title,
             content: content ?? .link(LinkContent(url: URL(string: "https://example.test/\(id)")!)))
}

private struct Request: Equatable {
    var cursor: String?
    var limit: Int
    var archived: Bool?
    var favourited: Bool?
}

private final class LibraryStub: KarakeepAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var statsResult: Result<UserStats, KarakeepError>
    private var pageResult: Result<Page<Bookmark>, KarakeepError>
    private var requests: [Request] = []
    private var gate: CheckedContinuation<Void, Never>?
    private var started: CheckedContinuation<Void, Never>?
    private var gated = false
    private var didStart = false

    init(stats: Result<UserStats, KarakeepError> = .success(libraryStats),
         page: Result<Page<Bookmark>, KarakeepError> = .success(Page(items: [], nextCursor: nil))) {
        statsResult = stats
        pageResult = page
    }

    var recorded: [Request] { lock.withLock { requests } }
    func setStats(_ r: Result<UserStats, KarakeepError>) { lock.withLock { statsResult = r } }
    func setPage(_ r: Result<Page<Bookmark>, KarakeepError>) { lock.withLock { pageResult = r } }
    func holdNextCall() { lock.withLock { gated = true; didStart = false } }

    func waitUntilCalled() async {
        await withCheckedContinuation { c in
            let ready = lock.withLock { () -> Bool in
                if didStart { return true }
                started = c
                return false
            }
            if ready { c.resume() }
        }
    }

    func release() { lock.withLock { gate.take() }?.resume() }

    func me() async throws(KarakeepError) -> User { User(id: "u", name: "U") }

    func stats() async throws(KarakeepError) -> UserStats {
        try lock.withLock { statsResult }.get()
    }

    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        lock.withLock { requests.append(Request(cursor: cursor, limit: limit, archived: archived, favourited: favourited)) }
        if lock.withLock({ gated }) {
            await withCheckedContinuation { c in
                lock.withLock {
                    gate = c
                    didStart = true
                    return started.take()
                }?.resume()
            }
        }
        return try lock.withLock { pageResult }.get()
    }
}

private let libraryStats = UserStats(numBookmarks: 120, numFavorites: 7, numArchived: 15,
                                     numTags: 9, numLists: 3, numHighlights: 4)

private let threePage = Page(items: [bookmark("a"), bookmark("b"), bookmark("c")], nextCursor: "c")

@MainActor
@Suite struct LibraryTests {
    @Test func statsDecodes() throws {
        let stats = try JSON.decoder.decode(UserStats.self, from: fixture("stats"))
        #expect(stats == UserStats(numBookmarks: 120, numFavorites: 7, numArchived: 15,
                                   numTags: 9, numLists: 3, numHighlights: 4))
    }

    @Test func loadSuccess() async {
        let library = Library(client: LibraryStub(page: .success(threePage)))
        #expect(library.phase == .idle)
        await library.load()
        #expect(library.phase == .loaded)
        #expect(library.bookmarks.count == 3)
        #expect(library.total == 105)
        #expect(library.nextCursor == "c")
        #expect(library.hasMore)
        library.selectedBookmarkID = "b"
        #expect(library.selectedBookmark?.id == "b")
    }

    @Test func loadRequestsFirstPageOf50Unarchived() async {
        let stub = LibraryStub(page: .success(threePage))
        await Library(client: stub).load()
        #expect(stub.recorded == [Request(cursor: nil, limit: 50, archived: false, favourited: nil)])
    }

    @Test func statsFailureFailsLoad() async {
        let stub = LibraryStub(stats: .failure(.server(status: 500)), page: .success(threePage))
        let library = Library(client: stub)
        await library.load()
        #expect(library.phase == .failed(.server(status: 500)))
        #expect(library.bookmarks.isEmpty)
        #expect(library.total == nil)
        stub.setStats(.success(libraryStats))
        await library.load()
        #expect(library.phase == .loaded)
        #expect(library.bookmarks.count == 3)
    }

    @Test func pageFailureFailsLoad() async {
        let stub = LibraryStub(page: .failure(.server(status: 500)))
        let library = Library(client: stub)
        await library.load()
        #expect(library.phase == .failed(.server(status: 500)))
        #expect(library.total == nil)
        stub.setPage(.success(threePage))
        await library.load()
        #expect(library.phase == .loaded)
        #expect(library.total == 105)
    }

    @Test func failureKeepsPreviousData() async {
        let stub = LibraryStub(page: .success(threePage))
        let library = Library(client: stub)
        await library.load()
        stub.setPage(.failure(.unreachable))
        await library.load()
        #expect(library.phase == .failed(.unreachable))
        #expect(library.bookmarks.count == 3)
        #expect(library.total == 105)
    }

    @Test func cancelledLoadChangesNothing() async {
        let stub = LibraryStub(page: .failure(.unreachable))
        stub.holdNextCall()
        let library = Library(client: stub)
        let task = Task { await library.load() }
        await stub.waitUntilCalled()
        task.cancel()
        stub.release()
        await task.value
        #expect(library.phase == .idle)
        #expect(library.bookmarks.isEmpty)
    }

    @Test func cancelledReloadKeepsLoaded() async {
        let stub = LibraryStub(page: .success(threePage))
        let library = Library(client: stub)
        await library.load()
        stub.setPage(.failure(.unreachable))
        stub.holdNextCall()
        let task = Task { await library.load() }
        await stub.waitUntilCalled()
        task.cancel()
        stub.release()
        await task.value
        #expect(library.phase == .loaded)
        #expect(library.bookmarks.count == 3)
        #expect(library.total == 105)
    }
}

@Suite struct BookmarkDisplayTests {
    private func link(_ url: String, crawled: String? = nil, title: String? = nil) -> Bookmark {
        bookmark("x", title: title, content: .link(LinkContent(url: URL(string: url)!, title: crawled)))
    }

    @Test func displayTitleFallbacks() {
        #expect(link("https://e.test/a", crawled: "Crawled", title: "  Mine  ").displayTitle == "Mine")
        #expect(link("https://e.test/a", crawled: "Crawled", title: "   ").displayTitle == "Crawled")
        #expect(link("https://e.test/a", crawled: "Crawled").displayTitle == "Crawled")
        #expect(link("https://e.test/a", crawled: " ").displayTitle == "https://e.test/a")
        #expect(link("https://e.test/a").displayTitle == "https://e.test/a")

        let note = bookmark("t", content: .text(TextContent(text: "\n  \nFirst line\nSecond")))
        #expect(note.displayTitle == "First line")
        let long = bookmark("t", content: .text(TextContent(text: String(repeating: "a", count: 200))))
        #expect(long.displayTitle.count == 120)
        let blank = bookmark("t", content: .text(TextContent(text: " \n ")))
        #expect(blank.displayTitle == "Untitled")

        let pdf = bookmark("p", content: .asset(AssetContent(assetType: "pdf", assetId: "p", fileName: "paper.pdf")))
        #expect(pdf.displayTitle == "paper.pdf")
        let noName = bookmark("p", content: .asset(AssetContent(assetType: "pdf", assetId: "p")))
        #expect(noName.displayTitle == "Untitled")
        #expect(bookmark("u", content: .unknown(type: "new")).displayTitle == "Untitled")
    }

    @Test func domainCases() {
        #expect(link("https://www.Example.com:8443/x").domain == "example.com")
        #expect(link("http://192.168.1.2/").domain == "192.168.1.2")
        #expect(link("mailto:a@b.test").domain == nil)
        #expect(bookmark("t", content: .text(TextContent(text: "hi"))).domain == nil)
    }
}
