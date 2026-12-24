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
    var list: String?
    var tag: String?
}

private final class LibraryStub: KarakeepAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var statsResult: Result<UserStats, KarakeepError>
    private var pageResult: Result<Page<Bookmark>, KarakeepError>
    private var requests: [Request] = []
    private var listsResult: Result<[BookmarkList], KarakeepError> = .success(someLists)
    private var tagsResult: Result<[KarakeepKit.Tag], KarakeepError> = .success(someTags)
    private var pages: [String: Page<Bookmark>] = [:]
    private var _listsCalls = 0, _tagsCalls = 0, _statsCalls = 0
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
    func setLists(_ r: Result<[BookmarkList], KarakeepError>) { lock.withLock { listsResult = r } }
    /// The page served for one list or tag id.
    func setPage(_ page: Page<Bookmark>, for id: String) { lock.withLock { pages[id] = page } }
    var listsCalls: Int { lock.withLock { _listsCalls } }
    var tagsCalls: Int { lock.withLock { _tagsCalls } }
    var statsCalls: Int { lock.withLock { _statsCalls } }
    /// Holds the next bookmarks request, and only that one, until `release()`.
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
    /// Takes the held request so that a second one can be held too.
    func takeGate() -> CheckedContinuation<Void, Never>? { lock.withLock { gate.take() } }

    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] { [] }
    func me() async throws(KarakeepError) -> User { User(id: "u", name: "U") }
    func pdfData(id: String) async throws(KarakeepError) -> Data { throw .server(status: 404) }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight { throw .server(status: 404) }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        throw .server(status: 404)
    }
    func deleteHighlight(id: String) async throws(KarakeepError) {}

    func stats() async throws(KarakeepError) -> UserStats {
        try lock.withLock { _statsCalls += 1; return statsResult }.get()
    }

    func lists() async throws(KarakeepError) -> [BookmarkList] {
        try lock.withLock { _listsCalls += 1; return listsResult }.get()
    }

    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] {
        try lock.withLock { _tagsCalls += 1; return tagsResult }.get()
    }

    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        try await serve(Request(cursor: cursor, limit: limit, archived: archived, favourited: favourited), id: nil)
    }

    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        try await serve(Request(cursor: cursor, limit: limit, list: id), id: id)
    }

    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        try await serve(Request(cursor: cursor, limit: limit, tag: id), id: id)
    }

    func assetData(id: String) async throws(KarakeepError) -> Data { Data(id.utf8) }

    /// The answer is fixed when the request is made, however long it is then held.
    private func serve(_ request: Request, id: String?) async throws(KarakeepError) -> Page<Bookmark> {
        let (result, hold) = lock.withLock { () -> (Result<Page<Bookmark>, KarakeepError>, Bool) in
            requests.append(request)
            defer { gated = false }
            return (id.flatMap { pages[$0] }.map { .success($0) } ?? pageResult, gated)
        }
        if hold {
            await withCheckedContinuation { c in
                lock.withLock {
                    gate = c
                    didStart = true
                    return started.take()
                }?.resume()
            }
        }
        return try result.get()
    }
}

private func list(_ id: String, _ name: String, parent: String? = nil, icon: String? = nil) -> BookmarkList {
    BookmarkList(id: id, name: name, icon: icon, parentId: parent)
}

private let someLists = [list("l2", "Reading"), list("l1", "Projects"), list("l3", "Papers", parent: "l2")]

private let someTags = [KarakeepKit.Tag(id: "t1", name: "zeta", numBookmarks: 2), KarakeepKit.Tag(id: "t2", name: "beta", numBookmarks: 9),
                        KarakeepKit.Tag(id: "t3", name: "Alpha", numBookmarks: 2), KarakeepKit.Tag(id: "t4", name: "none")]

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

    @Test func showTagSelectsOnlyKnownTags() async {
        let library = Library(client: LibraryStub())
        await library.load()
        library.showTag(id: "nope")
        #expect(library.selection == .all)
        library.showTag(id: "t2")
        #expect(library.selection == .tag("t2"))
    }

    @Test func assetDataPassesThrough() async throws {
        #expect(try await Library(client: LibraryStub()).assetData(id: "a1") == Data("a1".utf8))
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

    @Test func tagsAreMostUsedFirstThenByName() async {
        let library = Library(client: LibraryStub())
        await library.load()
        #expect(library.tags.map(\.id) == ["t2", "t3", "t1", "t4"])
        #expect(library.lists.map(\.id) == ["l1", "l2"])
        #expect(library.lists.last?.children.map(\.id) == ["l3"])
    }

    @Test func selectingAListOrTagRequestsItsFirst50() async {
        let stub = LibraryStub()
        let library = Library(client: stub)
        library.selection = .list("l3")
        await library.load()
        library.selection = .tag("t2")
        await library.load()
        #expect(stub.recorded == [Request(cursor: nil, limit: 50, list: "l3"), Request(cursor: nil, limit: 50, tag: "t2")])
    }

    @Test func switchingSelectionClearsRowsAtOnce() async {
        let library = Library(client: LibraryStub(page: .success(threePage)))
        await library.load()
        library.selectedBookmarkID = "b"
        library.selection = .all
        #expect(library.bookmarks.count == 3)
        #expect(library.selectedBookmarkID == "b")
        library.selection = .list("l1")
        #expect(library.bookmarks.isEmpty)
        #expect(library.nextCursor == nil)
        #expect(library.selectedBookmarkID == nil)
        #expect(library.phase == .idle)
    }

    @Test(arguments: [false, true])
    func olderLoadFinishingLateChangesNothing(cancelled: Bool) async {
        let stub = LibraryStub(page: .success(threePage))
        stub.setPage(Page(items: [bookmark("z")], nextCursor: nil), for: "l1")
        stub.holdNextCall()
        let library = Library(client: stub)
        let older = Task { await library.load() }
        await stub.waitUntilCalled()
        if cancelled { older.cancel() }
        library.selection = .list("l1")
        await library.load()
        stub.release()
        await older.value
        #expect(library.bookmarks.map(\.id) == ["z"])
        #expect(library.nextCursor == nil)
        #expect(library.phase == .loaded)
    }

    @Test func loadStartedBeforeASelectionChangeWritesNothing() async {
        let stub = LibraryStub(page: .success(threePage))
        stub.holdNextCall()
        let library = Library(client: stub)
        let older = Task { await library.load() }
        await stub.waitUntilCalled()
        library.selection = .list("l1")
        stub.release()
        await older.value
        #expect(library.bookmarks.isEmpty)
        #expect(library.phase == .idle)
    }

    @Test func cancellingTheNewestOfTwoLoadsDoesNotLeaveItLoading() async {
        let stub = LibraryStub(page: .success(threePage))
        stub.holdNextCall()
        let library = Library(client: stub)
        let older = Task { await library.load() }
        await stub.waitUntilCalled()
        let olderGate = stub.takeGate()
        stub.holdNextCall()
        let newer = Task { await library.load() }
        await stub.waitUntilCalled()
        newer.cancel()
        stub.release()
        await newer.value
        #expect(library.phase == .idle)
        olderGate?.resume()
        await older.value
        #expect(library.phase == .idle)
        #expect(library.bookmarks.isEmpty)
    }

    @Test func listsFailureFailsLoadAndRetryRecovers() async {
        let stub = LibraryStub(page: .success(threePage))
        stub.setLists(.failure(.server(status: 500)))
        let library = Library(client: stub)
        await library.load()
        #expect(library.phase == .failed(.server(status: 500)))
        #expect(library.bookmarks.isEmpty)
        #expect(library.tags.isEmpty)
        stub.setLists(.success(someLists))
        await library.load()
        #expect(library.phase == .loaded)
        #expect(library.lists.count == 2)
        #expect(library.tags.count == 4)
    }

    @Test func listsAndTagsAreFetchedOnceStatsEveryTime() async {
        let stub = LibraryStub()
        let library = Library(client: stub)
        await library.load()
        library.selection = .list("l1")
        await library.load()
        library.selection = .tag("t1")
        await library.load()
        #expect(stub.listsCalls == 1)
        #expect(stub.tagsCalls == 1)
        #expect(stub.statsCalls == 3)
        #expect(library.lists.count == 2)
    }

    @Test func titleAndCountFollowTheSelection() async {
        let stub = LibraryStub(page: .success(threePage))
        stub.setPage(Page(items: [bookmark("z")], nextCursor: nil), for: "l3")
        let library = Library(client: stub)
        #expect(library.title == "All bookmarks")
        #expect(library.count == nil)
        await library.load()
        #expect(library.count == 105)

        library.selection = .list("l3")
        #expect(library.title == "Papers")
        #expect(library.count == nil)
        await library.load()
        #expect(library.count == 1)

        library.selection = .list("l1")
        await library.load()
        #expect(library.hasMore)
        #expect(library.count == nil)

        library.selection = .tag("t2")
        #expect(library.title == "beta")
        #expect(library.count == 9)
    }
}

@Suite struct ListTreeTests {
    private func flat(_ nodes: [ListNode]) -> [String] {
        nodes.flatMap { [$0.id] + flat($0.children) }
    }

    @Test func nestsAndSortsEveryLevelByNameThenID() {
        let tree = ListNode.tree([
            list("c", "item 10"), list("b", "Item 2"), list("e", "same", parent: "b"),
            list("d", "same", parent: "b"), list("f", "deep", parent: "d"),
        ])
        #expect(tree.map(\.id) == ["b", "c"])
        #expect(tree[0].children.map(\.id) == ["d", "e"])
        #expect(tree[0].children[0].children.map(\.id) == ["f"])
    }

    @Test func missingParentIsTopLevel() {
        #expect(ListNode.tree([list("a", "A", parent: "gone")]).map(\.id) == ["a"])
    }

    @Test func selfParentAppearsOnce() {
        #expect(flat(ListNode.tree([list("a", "A", parent: "a")])) == ["a"])
    }

    @Test func cyclesKeepEveryListExactlyOnce() {
        let tree = ListNode.tree([
            list("tail", "A tail", parent: "x"), list("x", "X", parent: "y"), list("y", "Y", parent: "x"),
        ])
        #expect(flat(tree).sorted() == ["tail", "x", "y"])
        // The list hanging off the cycle stays under its parent.
        #expect(tree.count == 1)
    }

    @Test(arguments: [("🌐", "🌐"), ("🗄️", "🗄️"), (" 📚 ", "📚"), ("🇬🇧", "🇬🇧"), ("book", nil), ("", nil),
                      ("1", nil), ("#", nil), ("🌐🌐", nil), (nil, nil)] as [(String?, String?)])
    func emojiIcon(icon: String?, emoji: String?) {
        #expect(list("a", "A", icon: icon).emoji == emoji)
    }
}

@Suite struct TagColorTests {
    /// FNV-1a 64 of "tag_1" mod 5 is 2: the same tag keeps its colour across launches.
    @Test func pinnedValue() {
        #expect(TagColor.forTag(id: "tag_1") == .yellow)
    }

    @Test func allFiveAreReachable() {
        #expect(Set((0..<100).map { TagColor.forTag(id: "tag_\($0)") }).count == TagColor.allCases.count)
        #expect(TagColor.allCases.count == 5)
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
