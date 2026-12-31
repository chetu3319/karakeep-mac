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
    var query: String?
}

private final class LibraryStub: KarakeepAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var statsResult: Result<UserStats, KarakeepError>
    private var pageResult: Result<Page<Bookmark>, KarakeepError>
    private var requests: [Request] = []
    private var listsResult: Result<[BookmarkList], KarakeepError> = .success(someLists)
    private var tagsResult: Result<[KarakeepKit.Tag], KarakeepError> = .success(someTags)
    private var pages: [String: Page<Bookmark>] = [:]
    private var laterPages: [String: Result<Page<Bookmark>, KarakeepError>] = [:]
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
    /// What follows a cursor.
    func setPage(_ r: Result<Page<Bookmark>, KarakeepError>, after cursor: String) { lock.withLock { laterPages[cursor] = r } }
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

    private var linkResult: Result<AddedBookmark, KarakeepError> = .failure(.server(status: 501))
    private var listError: KarakeepError?
    private var readings: [Bookmark] = []
    private var _filed: [String] = []
    private var _links: [URL] = []
    private var _notes: [Bookmark] = []
    private var _reads = 0

    func setLink(_ r: Result<AddedBookmark, KarakeepError>) { lock.withLock { linkResult = r } }
    func setListError(_ e: KarakeepError?) { lock.withLock { listError = e } }
    /// What each look at one bookmark gives, in turn; the last is given again.
    func setReadings(_ b: [Bookmark]) { lock.withLock { readings = b } }
    func setTags(_ t: [KarakeepKit.Tag]) { lock.withLock { tagsResult = .success(t) } }
    /// The bookmarks put in lists, as "bookmark>list".
    var filed: [String] { lock.withLock { _filed } }
    var links: [URL] { lock.withLock { _links } }
    var notes: [Bookmark] { lock.withLock { _notes } }
    var reads: Int { lock.withLock { _reads } }

    func addLink(_ url: URL) async throws(KarakeepError) -> AddedBookmark {
        try lock.withLock { _links.append(url); return linkResult }.get()
    }

    private var savedAt: [String: Result<String?, KarakeepError>] = [:]
    private var _checked: [String] = []
    func setSaved(_ r: Result<String?, KarakeepError>, at url: String) { lock.withLock { savedAt[url] = r } }
    var checked: [String] { lock.withLock { _checked } }

    func savedBookmark(at url: URL) async throws(KarakeepError) -> Bookmark.ID? {
        try lock.withLock { _checked.append(url.absoluteString); return savedAt[url.absoluteString] ?? .success(nil) }.get()
    }

    func addNote(text: String, title: String?) async throws(KarakeepError) -> Bookmark {
        let note = Bookmark(id: "note", createdAt: .now, title: title, content: .text(TextContent(text: text)))
        lock.withLock { _notes.append(note) }
        return note
    }

    func addBookmark(id: String, toList list: String) async throws(KarakeepError) {
        if let error = lock.withLock({ () -> KarakeepError? in _filed.append("\(id)>\(list)"); return listError }) { throw error }
    }

    func bookmark(id: String) async throws(KarakeepError) -> Bookmark {
        let next = lock.withLock { () -> Bookmark? in
            _reads += 1
            return readings.count > 1 ? readings.removeFirst() : readings.first
        }
        guard let next else { throw .server(status: 500) }
        return next
    }

    private var changeError: KarakeepError?
    private var _changes: [String: [BookmarkChange]] = [:]
    func setChangeError(_ e: KarakeepError?) { lock.withLock { changeError = e } }
    var changes: [String: [BookmarkChange]] { lock.withLock { _changes } }
    /// Runs while a change is on its way.
    var duringChange: (@Sendable () async -> Void)?

    func updateBookmark(id: String, _ change: BookmarkChange) async throws(KarakeepError) {
        lock.withLock { _changes[id, default: []].append(change) }
        await duringChange?()
        if let error = lock.withLock({ changeError }) { throw error }
    }

    private var deleteError: KarakeepError?
    private var _deletes: [String] = []
    /// Runs while the counts are on their way.
    var duringStats: (@Sendable () async -> Void)?
    private var _forgotten: Set<String> = []
    var forgotten: Set<String> { lock.withLock { _forgotten } }
    func forgetPDFs(ids: Set<String>) async { lock.withLock { _forgotten.formUnion(ids) } }
    func setDeleteError(_ e: KarakeepError?) { lock.withLock { deleteError = e } }
    var deletes: [String] { lock.withLock { _deletes } }
    /// Runs while a delete is on its way.
    var duringDelete: (@Sendable () async -> Void)?

    func deleteBookmark(id: String) async throws(KarakeepError) {
        lock.withLock { _deletes.append(id) }
        await duringDelete?()
        if let error = lock.withLock({ deleteError }) { throw error }
    }

    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] { [] }
    func me() async throws(KarakeepError) -> User { User(id: "u", name: "U") }
    func pdfData(id: String) async throws(KarakeepError) -> Data { throw .server(status: 404) }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight { throw .server(status: 404) }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        throw .server(status: 404)
    }
    func deleteHighlight(id: String) async throws(KarakeepError) {}

    func stats() async throws(KarakeepError) -> UserStats {
        await duringStats?()
        return try lock.withLock { _statsCalls += 1; return statsResult }.get()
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

    func search(query: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        try await serve(Request(cursor: cursor, limit: limit, query: query), id: "search \(query)")
    }

    func assetData(id: String) async throws(KarakeepError) -> Data { Data(id.utf8) }

    /// The answer is fixed when the request is made, however long it is then held.
    private func serve(_ request: Request, id: String?) async throws(KarakeepError) -> Page<Bookmark> {
        let (result, hold) = lock.withLock { () -> (Result<Page<Bookmark>, KarakeepError>, Bool) in
            requests.append(request)
            defer { gated = false }
            if let later = request.cursor.flatMap({ laterPages[$0] }) { return (later, gated) }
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

    @Test func rowsShowBeforeTheCountsArrive() async {
        let stub = LibraryStub(page: .success(threePage))
        let (counts, arrive) = AsyncStream.makeStream(of: Void.self)
        stub.duringStats = { for await _ in counts { return } }
        let library = Library(client: stub)
        let load = Task { await library.load() }
        for _ in 0..<200 where library.bookmarks.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(library.bookmarks.count == 3)
        #expect(library.phase == .loading && library.total == nil)
        arrive.yield()
        await load.value
        #expect(library.phase == .loaded && library.total == 105)
    }

    @Test func deletingABookmarkDropsItsKeptFile() async {
        let pdf = bookmark("a", content: .asset(AssetContent(assetType: "pdf", assetId: "file")))
        let stub = LibraryStub(page: .success(Page(items: [pdf], nextCursor: nil)))
        let library = Library(client: stub)
        await library.load()
        await library.delete(pdf)
        #expect(stub.forgotten == ["file"])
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

private let address = URL(string: "https://example.test/new")!

private func saved(_ id: String = "new", crawl: String? = "pending", tagging: String? = "pending",
                   title: String? = nil, tags: [TagRef] = []) -> Bookmark {
    Bookmark(id: id, createdAt: Date(timeIntervalSince1970: 0), title: title, tags: tags,
             content: .link(LinkContent(url: address, crawlStatus: crawl)), taggingStatus: tagging)
}

private func waitUntil(_ condition: @MainActor () -> Bool) async {
    for _ in 0..<200 where await !condition() { try? await Task.sleep(for: .milliseconds(5)) }
}

@MainActor
@Suite struct AddLinkLibraryTests {
    private func setUp(existed: Bool = false, bookmark: Bookmark = saved(), delays: [Duration] = [],
                       notice: Duration = .seconds(60)) async -> (LibraryStub, Library) {
        let stub = LibraryStub(page: .success(threePage))
        stub.setLink(.success(AddedBookmark(bookmark: bookmark, alreadyExisted: existed)))
        let library = Library(client: stub, followUpDelays: delays, noticeDuration: notice)
        await library.load()
        return (stub, library)
    }

    @Test func aNewLinkGoesToTheTopAndIsChosen() async throws {
        let (stub, library) = await setUp()
        try await library.add(address)
        #expect(stub.links == [address])
        #expect(stub.filed.isEmpty)
        #expect(library.selection == .all)
        #expect(library.bookmarks.map(\.id) == ["new", "a", "b", "c"])
        #expect(library.selectedBookmarkID == "new")
        #expect(library.added?.id == "new")
        #expect(library.alreadySaved == nil)
        // Reloaded, so that the totals are the server's.
        await waitUntil { stub.statsCalls == 2 }
        #expect(stub.statsCalls == 2)
    }

    @Test func aMixedDraftAppendsToAnExistingNote() async throws {
        var old = saved()
        old.note = "First thought"
        let (stub, library) = await setUp(existed: true, bookmark: old)
        let draft = BookmarkDraft(text: "More thoughts\nhttps://example.test/new")
        try await library.add(draft)
        #expect(stub.links == [address])
        #expect(stub.notes.isEmpty)
        #expect(stub.changes["new"] == [BookmarkChange(note: "First thought\n\nMore thoughts")])
        #expect(library.selectedBookmark?.note == "First thought\n\nMore thoughts")
    }

    @Test func retryingDetailsAndThenListDoesNotRepeatCompletedWrites() async throws {
        let (stub, library) = await setUp()
        stub.setChangeError(.unreachable)
        stub.setListError(.unreachable)
        let draft = BookmarkDraft(text: "https://example.test/new\nRead again")
        do {
            try await library.add(draft, to: "l1")
            Issue.record("Expected the details request to fail")
        } catch {
            guard case .details = error else { throw error }
            stub.setChangeError(nil)
            do {
                try await library.retry(error, to: "l1")
                Issue.record("Expected the list request to fail")
            } catch {
                guard case .list = error else { throw error }
                stub.setListError(nil)
                try await library.retry(error, to: "l1")
            }
        }
        #expect(stub.links == [address])
        #expect(stub.changes["new"] == [BookmarkChange(note: "Read again"), BookmarkChange(note: "Read again")])
        #expect(stub.filed == ["new>l1", "new>l1"])
        #expect(library.selectedBookmark?.note == "Read again")
    }

    /// What the Share button saved comes in by itself, and is followed until its page has been read.
    @Test func savedElsewhereComesInWithoutMovingAnything() async throws {
        let (stub, library) = await setUp(delays: [.milliseconds(1)])
        library.selectedBookmarkID = "b"
        stub.setReadings([saved()])
        stub.setPage(.success(Page(items: [saved()] + threePage.items, nextCursor: nil)))
        await library.loadSavedElsewhere()
        #expect(library.bookmarks.map(\.id) == ["new", "a", "b", "c"])
        #expect(library.selectedBookmarkID == "b")
        #expect(library.added == nil)
        await waitUntil { stub.reads > 0 }
        #expect(stub.reads > 0)
    }

    // MARK: Without leaving what is read

    @Test(arguments: [SidebarItem.all, .list("l1"), .tag("t1"), .favourites])
    func addedQuietlyNothingMoves(_ item: SidebarItem) async throws {
        let (stub, library) = await setUp(delays: [.milliseconds(1)])
        stub.setReadings([saved()])
        library.selection = item
        await library.load()
        library.selectedBookmarkID = "b"
        let bookmark = try await library.addQuietly(address)
        #expect(bookmark.id == "new" && stub.links == [address])
        #expect(library.selection == item && library.selectedBookmarkID == "b" && library.query.isEmpty)
        // It is in no list, under no tag and no favourite yet.
        #expect(library.bookmarks.map(\.id) == (item == .all ? ["new", "a", "b", "c"] : ["a", "b", "c"]))
        #expect(library.total == 106 && library.added == nil)
        // Followed until its page has been read.
        await waitUntil { stub.reads > 0 }
        #expect(stub.reads > 0)
    }

    @Test func addedQuietlyASearchGoesOn() async throws {
        let (stub, library) = await setUp()
        stub.setPage(Page(items: [bookmark("b"), bookmark("s")], nextCursor: nil), for: "search fox")
        await library.search("fox")
        library.selectedBookmarkID = "s"
        try await library.addQuietly(address)
        #expect(library.query == "fox" && library.listedQuery == "fox")
        #expect(library.bookmarks.map(\.id) == ["b", "s"] && library.selectedBookmarkID == "s")
    }

    @Test func addedQuietlyWhileTheListIsLoading() async throws {
        let (stub, library) = await setUp()
        library.selectedBookmarkID = "b"
        stub.holdNextCall()
        let loading = Task { await library.load() }
        await stub.waitUntilCalled()
        stub.setPage(.success(Page(items: [saved()] + threePage.items, nextCursor: nil)))
        try await library.addQuietly(address)
        stub.release()
        await loading.value
        #expect(library.bookmarks.map(\.id) == ["new", "a", "b", "c"] && library.phase == .loaded)
        #expect(library.selectedBookmarkID == "b")
    }

    @Test func addedQuietlyAnOldOneStaysWhereItIs() async throws {
        let (_, library) = await setUp(existed: true, bookmark: bookmark("c", title: "Newer title"))
        try await library.addQuietly(address)
        #expect(library.bookmarks.map(\.id) == ["a", "b", "c"] && library.total == 105)
        #expect(library.bookmarks.last?.title == "Newer title")
    }

    @Test func aRefusalQuietlyChangesNothing() async throws {
        let (stub, library) = await setUp()
        stub.setLink(.failure(.unreachable))
        await #expect(throws: AddFailure.link(.unreachable)) { try await library.addQuietly(address) }
        #expect(library.bookmarks.count == 3 && library.total == 105 && library.actionFailure == nil)
    }

    @Test func whetherItIsSavedIsAsked() async {
        let (stub, library) = await setUp()
        let abstract = URL(string: "https://arxiv.org/abs/1706.03762")!
        #expect(await library.savedID(of: address) == nil)
        #expect(stub.checked == [address.absoluteString])
        #expect(await library.savedID(of: abstract) == nil)
        #expect(stub.checked.dropFirst() == ["https://arxiv.org/abs/1706.03762", "https://arxiv.org/pdf/1706.03762"])
        // One refusal doesn't hide the other's answer.
        stub.setSaved(.failure(.unreachable), at: "https://arxiv.org/abs/1706.03762")
        #expect(await library.savedID(of: abstract) == nil)
        stub.setSaved(.success("p"), at: "https://arxiv.org/pdf/1706.03762")
        #expect(await library.savedID(of: abstract) == "p")
    }

    @Test func aListedPaperIsKnownInAnyForm() async {
        let (stub, library) = await setUp()
        let paper = bookmark("v", content: .link(LinkContent(url: URL(string: "https://arxiv.org/html/1706.03762v7")!)))
        stub.setPage(.success(Page(items: [paper], nextCursor: nil)))
        await library.load()
        #expect(await library.savedID(of: URL(string: "https://arxiv.org/abs/1706.03762")!) == "v" && stub.checked.isEmpty)
    }

    @Test func opensOneThatIsNotListed() async {
        let (stub, library) = await setUp()
        stub.setReadings([saved()])
        library.selectedBookmarkID = "a"
        await library.open("b", title: "B")
        #expect(library.selectedBookmarkID == "b" && stub.reads == 0)
        await library.open("new", title: "New")
        #expect(library.selectedBookmark?.id == "new" && library.selection == .all)
        stub.setReadings([])
        await library.open("gone", title: "Gone")
        #expect(library.selectedBookmarkID == "new")
        #expect(library.actionFailure?.heading == "“Gone” couldn't be opened.")
    }

    @Test func fromATagItGoesToAll() async throws {
        let (_, library) = await setUp()
        library.selection = .tag("t1")
        await library.load()
        try await library.add(address)
        #expect(library.selection == .all)
        #expect(library.selectedBookmarkID == "new")
        #expect(library.selectedBookmark?.id == "new")
    }

    @Test func withAListItIsPutThereAndTheListIsChosen() async throws {
        let (stub, library) = await setUp()
        library.selection = .tag("t1")
        try await library.add(address, to: "l1")
        #expect(stub.filed == ["new>l1"])
        #expect(library.selection == .list("l1"))
        #expect(library.selectedBookmarkID == "new")
    }

    @Test func theListOnScreenKeepsItAtItsTop() async throws {
        let (_, library) = await setUp()
        library.selection = .list("l1")
        await library.load()
        try await library.add(address, to: "l1")
        #expect(library.selection == .list("l1"))
        #expect(library.bookmarks.first?.id == "new")
    }

    @Test func allShowsWhatWasPutInAList() async throws {
        let (stub, library) = await setUp()
        try await library.add(address, to: "l1")
        #expect(stub.filed == ["new>l1"])
        #expect(library.selection == .all)
        #expect(library.bookmarks.first?.id == "new")
    }

    @Test func oneAlreadyThereIsNotDoubled() async throws {
        let (_, library) = await setUp(existed: true, bookmark: saved("b", crawl: "success", tagging: "success"))
        try await library.add(address)
        #expect(library.bookmarks.map(\.id) == ["b", "a", "c"])
        #expect(library.selectedBookmarkID == "b")
        #expect(library.alreadySaved == "b")
    }

    @Test func theNoticeEndsByItself() async throws {
        let (_, library) = await setUp(existed: true, notice: .milliseconds(20))
        try await library.add(address)
        #expect(library.alreadySaved == "new")
        await waitUntil { library.alreadySaved == nil }
        #expect(library.alreadySaved == nil)
    }

    @Test func choosingSomethingElseEndsTheNotice() async throws {
        let (_, library) = await setUp(existed: true)
        try await library.add(address)
        library.selectedBookmarkID = "new"
        #expect(library.alreadySaved == "new")
        library.selectedBookmarkID = "a"
        #expect(library.alreadySaved == nil)
        try await library.add(address)
        library.selection = .tag("t1")
        #expect(library.alreadySaved == nil)
    }

    @Test(arguments: [(KarakeepError.unauthorized, "This API key isn't allowed to add links."),
                      (.server(status: 500), "The server had a problem (error 500).")])
    func aRefusedLinkChangesNothing(error: KarakeepError, message: String) async {
        let (stub, library) = await setUp()
        stub.setLink(.failure(error))
        library.selectedBookmarkID = "b"
        await #expect(throws: AddFailure.link(error)) { try await library.add(address, to: "l1") }
        #expect(AddFailure.link(error).message == message)
        #expect(stub.filed.isEmpty)
        #expect(library.bookmarks.map(\.id) == ["a", "b", "c"])
        #expect(library.selectedBookmarkID == "b")
        #expect(library.added == nil)
    }

    @Test func aListFailureCanBeRetriedWithTheSavedLink() async throws {
        let (stub, library) = await setUp()
        stub.setListError(.server(status: 500))
        library.selection = .tag("t1")
        await library.load()
        do {
            try await library.add(address, to: "l1")
            Issue.record("Expected the list request to fail")
        } catch {
            #expect(error.message == "The link was saved, but couldn't be put in the list. The server had a problem (error 500).")
            #expect(library.selection == .tag("t1"))
            #expect(library.selectedBookmarkID == nil)
            stub.setListError(nil)
            try await library.retry(error, to: "l1")
        }
        #expect(stub.links == [address])
        #expect(stub.filed == ["new>l1", "new>l1"])
        #expect(library.selection == .list("l1"))
        #expect(library.alreadySaved == nil)
    }

    @Test func aListFailureInAllStillShowsTheLink() async {
        let (stub, library) = await setUp()
        stub.setListError(.unreachable)
        let result = AddedBookmark(bookmark: saved(), alreadyExisted: false)
        await #expect(throws: AddFailure.list(result, .unreachable)) { try await library.add(address, to: "l1") }
        #expect(library.selection == .all)
        #expect(library.bookmarks.first?.id == "new")
        #expect(library.selectedBookmarkID == "new")
    }

    @Test func aLoadAlreadyRunningCannotLoseIt() async throws {
        let (stub, library) = await setUp()
        stub.holdNextCall()
        let older = Task { await library.load() }
        await stub.waitUntilCalled()
        // The server has it by the time of the reload.
        stub.setPage(.success(Page(items: [saved(), bookmark("a")], nextCursor: nil)))
        stub.holdNextCall()
        try await library.add(address)
        let olderGate = stub.takeGate()
        olderGate?.resume()
        await older.value
        #expect(library.bookmarks.first?.id == "new")
        await stub.waitUntilCalled()
        stub.release()
        await waitUntil { library.phase == .loaded }
        #expect(library.bookmarks.map(\.id) == ["new", "a"])
    }

    @Test func itIsAskedForUntilReadAndTagged() async throws {
        let (stub, library) = await setUp(delays: Array(repeating: .milliseconds(1), count: 9))
        let done = saved(crawl: "success", tagging: "success", title: "Read")
        stub.setReadings([saved(), saved(crawl: "success", title: "Half"), done])
        stub.setPage(.success(Page(items: [saved()], nextCursor: nil)))
        try await library.add(address)
        await waitUntil { library.selectedBookmark?.title == "Read" }
        #expect(library.selectedBookmark == done)
        #expect(library.added == done)
        try await Task.sleep(for: .milliseconds(50))
        #expect(stub.reads == 3)
    }

    @Test func itGivesUpAtTheEndOfTheDelays() async throws {
        let (stub, library) = await setUp(delays: Array(repeating: .milliseconds(1), count: 3))
        stub.setReadings([saved()])
        try await library.add(address)
        await waitUntil { stub.reads == 3 }
        try await Task.sleep(for: .milliseconds(50))
        #expect(stub.reads == 3)
    }

    @Test func unknownTagsAreFetched() async throws {
        let (stub, library) = await setUp(delays: [.milliseconds(1)])
        stub.setReadings([saved(crawl: "success", tagging: "success", tags: [TagRef(id: "t9", name: "maps")])])
        stub.setTags(someTags + [KarakeepKit.Tag(id: "t9", name: "maps", numBookmarks: 1)])
        #expect(library.tags.count == 4)
        try await library.add(address)
        await waitUntil { library.tags.count == 5 }
        #expect(library.tags.contains { $0.id == "t9" })
        #expect(stub.tagsCalls == 2)
    }

    @Test func theAddedOneShowsWhileTheListDoesNot() async throws {
        let (_, library) = await setUp()
        library.selection = .tag("t1")
        try await library.add(address)
        #expect(library.bookmarks.isEmpty)
        #expect(library.selectedBookmark?.id == "new")
        // Still, when the page leaves it far down.
        await library.load()
        #expect(library.selectedBookmark?.id == "new")
    }

    @Test func onlyManualListsCanBeChosen() async {
        let stub = LibraryStub()
        stub.setLists(.success([list("l2", "Reading"), list("l3", "Papers", parent: "l2"),
                                BookmarkList(id: "s", name: "Smart", type: "smart"), list("l1", "Projects")]))
        let library = Library(client: stub)
        await library.load()
        #expect(library.manualLists.map(\.list.id) == ["l1", "l2", "l3"])
        #expect(library.manualLists.map(\.depth) == [0, 0, 1])
    }
}

@MainActor @Suite struct AddNoteLibraryTests {
    @Test func multipleLinksSaveAsOneIntactTextBookmark() async throws {
        let stub = LibraryStub()
        let library = Library(client: stub)
        let text = "Compare\nhttps://a.test\nhttps://b.test"
        try await library.add(BookmarkDraft(text: text, title: "Reading"))
        #expect(stub.links.isEmpty)
        #expect(stub.notes.count == 1)
        #expect(stub.notes.first?.title == "Reading")
        #expect(stub.notes.first?.content == .text(TextContent(text: text)))
    }

    @Test func blankNotesAreRejectedBeforeSending() async {
        let stub = LibraryStub()
        let library = Library(client: stub)
        await #expect(throws: AddFailure.emptyNote) { try await library.addNote(text: " \n\t", title: "Title") }
        #expect(stub.notes.isEmpty)
    }

    @Test func savingAStandaloneNoteSelectsItAndEndsSearch() async throws {
        let stub = LibraryStub()
        let library = Library(client: stub)
        await library.search("papers")
        try await library.addNote(text: "A question\n\n  Follow up")
        #expect(library.query.isEmpty)
        #expect(library.selectedBookmark?.displayTitle == "A question")
        #expect(library.selectedBookmark?.content == .text(TextContent(text: "A question\n\n  Follow up")))
        #expect(stub.filed.isEmpty)
        #expect(stub.links.isEmpty)
    }

    @Test func retryingAListFailureFilesTheSavedNoteOnce() async throws {
        let stub = LibraryStub()
        let library = Library(client: stub)
        stub.setListError(.unreachable)
        do {
            try await library.addNote(text: "A question", title: "  Ideas  ", to: "l1")
            Issue.record("Expected the list request to fail")
        } catch {
            guard case .list(let result, .unreachable) = error else { throw error }
            #expect(result.bookmark.title == "Ideas")
            #expect(library.selectedBookmark == result.bookmark)
            stub.setListError(nil)
            try await library.retry(error, to: "l1")
        }
        #expect(stub.notes.count == 1)
        #expect(stub.filed == ["note>l1", "note>l1"])
        #expect(library.selectedBookmarkID == "note")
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

@MainActor
@Suite struct DeleteTests {
    private func loaded(_ stub: LibraryStub) async -> Library {
        let library = Library(client: stub)
        await library.load()
        return library
    }

    @Test func theRowGoesAtOnceAndTheCountsFollow() async {
        let stub = LibraryStub(page: .success(threePage))
        let library = await loaded(stub)
        library.selectedBookmarkID = "b"
        let tagsCalls = stub.tagsCalls
        stub.duringDelete = { [library] in
            await MainActor.run {
                #expect(library.bookmarks.map(\.id) == ["a", "c"])
                #expect(library.selectedBookmark == nil)
            }
            // A load that still has it does not bring it back.
            await library.load()
            await MainActor.run { #expect(library.bookmarks.map(\.id) == ["a", "c"]) }
            stub.setStats(.success(UserStats(numBookmarks: 119, numFavorites: 7, numArchived: 15,
                                             numTags: 9, numLists: 3, numHighlights: 4)))
        }
        await library.delete(bookmark("b"))
        #expect(stub.deletes == ["b"])
        #expect(library.bookmarks.map(\.id) == ["a", "c"])
        #expect(library.total == 104)
        #expect(stub.tagsCalls == tagsCalls + 1)
        #expect(library.actionFailure == nil)
        await library.delete(bookmark("b"))
        #expect(stub.deletes == ["b"])
    }

    @Test func aFailedDeletePutsItBackInItsPlace() async {
        let stub = LibraryStub(page: .success(threePage))
        let library = await loaded(stub)
        library.selectedBookmarkID = "a"
        stub.setDeleteError(.unauthorized)
        await library.delete(bookmark("b", title: "B"))
        #expect(library.bookmarks.map(\.id) == ["a", "b", "c"])
        #expect(library.selectedBookmarkID == "a")
        #expect(library.actionFailure == ActionFailure(action: .delete, title: "B", error: .unauthorized))
        #expect(library.actionFailure?.message == "This API key isn't allowed to delete bookmarks.")
        // It can be tried again.
        stub.setDeleteError(nil)
        await library.delete(bookmark("b"))
        #expect(library.bookmarks.map(\.id) == ["a", "c"])
    }
}

@MainActor
@Suite struct LoadMoreTests {
    private func page(_ ids: [String], next: String? = nil) -> Page<Bookmark> {
        Page(items: ids.map { bookmark($0) }, nextCursor: next)
    }

    /// Two pages, a b c and then d e.
    private func setUp() async -> (LibraryStub, Library) {
        let stub = LibraryStub(page: .success(threePage))
        stub.setPage(.success(page(["d", "e"])), after: "c")
        let library = Library(client: stub)
        await library.load()
        return (stub, library)
    }

    @Test func theNextPageGoesBelow() async {
        let (stub, library) = await setUp()
        await library.loadMore()
        #expect(library.bookmarks.map(\.id) == ["a", "b", "c", "d", "e"])
        #expect(!library.hasMore && library.more == .idle)
        #expect(stub.recorded.last == Request(cursor: "c", limit: 50, archived: false, favourited: nil))
        // At the end there is nothing to ask for.
        await library.loadMore()
        #expect(stub.recorded.count == 2)
    }

    @Test func aListAndATagGoOnInThemselves() async {
        let (stub, library) = await setUp()
        for (item, request) in [(SidebarItem.list("l1"), Request(cursor: "c", limit: 50, list: "l1")),
                                (.tag("t1"), Request(cursor: "c", limit: 50, tag: "t1"))] {
            library.selection = item
            let asked = stub.recorded.count
            await library.loadMore()
            #expect(stub.recorded.count == asked, "Nothing goes below a list that has yet to arrive")
            await library.load()
            await library.loadMore()
            #expect(stub.recorded.last == request)
            #expect(library.bookmarks.count == 5)
        }
    }

    /// One saved elsewhere since moves the pages along by one.
    @Test func oneAlreadyListedIsNotDoubled() async {
        let (stub, library) = await setUp()
        stub.setPage(.success(page(["c"], next: "c2")), after: "c")
        stub.setPage(.success(page(["c", "d"])), after: "c2")
        await library.loadMore()
        #expect(library.bookmarks.map(\.id) == ["a", "b", "c", "d"], "A page with nothing new is passed over")
    }

    @Test func aCursorThatRepeatsEndsTheList() async {
        let (stub, library) = await setUp()
        stub.setPage(.success(page(["d"], next: "c")), after: "c")
        await library.loadMore()
        #expect(library.bookmarks.count == 4 && !library.hasMore)
    }

    @Test func aFailureKeepsTheRowsAndCanBeTriedAgain() async {
        let (stub, library) = await setUp()
        stub.setPage(.failure(.unreachable), after: "c")
        await library.loadMore()
        #expect(library.more == .failed(.unreachable) && library.phase == .loaded)
        #expect(library.bookmarks.count == 3 && library.hasMore)
        stub.setPage(.success(page(["d"])), after: "c")
        await library.loadMore()
        #expect(library.more == .idle && library.bookmarks.count == 4)
    }

    @Test func onlyOneIsAskedForAtATime() async {
        let (stub, library) = await setUp()
        stub.holdNextCall()
        let first = Task { await library.loadMore() }
        await stub.waitUntilCalled()
        #expect(library.more == .loading)
        await library.loadMore()
        #expect(stub.recorded.count == 2)
        stub.release()
        await first.value
        #expect(library.bookmarks.count == 5)
    }

    @Test func oneForAnotherListIsDropped() async {
        let (stub, library) = await setUp()
        stub.holdNextCall()
        let late = Task { await library.loadMore() }
        await stub.waitUntilCalled()
        stub.setPage(page(["x"]), for: "l1")
        library.selection = .list("l1")
        await library.load()
        stub.release()
        await late.value
        #expect(library.bookmarks.map(\.id) == ["x"])
        #expect(library.more == .idle && !library.hasMore)
    }

    /// Whoever deletes far down a list stays there.
    @Test func deletingKeepsWhatWasLoaded() async {
        let (stub, library) = await setUp()
        await library.loadMore()
        stub.setPage(.success(page(["a", "b", "c"], next: "c")))
        await library.delete(bookmark("e"))
        #expect(library.bookmarks.map(\.id) == ["a", "b", "c", "d"] && !library.hasMore)
        // The first page then reaches one further down.
        stub.setPage(.success(page(["a", "c", "d"], next: "d")))
        await library.delete(bookmark("b"))
        #expect(library.bookmarks.map(\.id) == ["a", "c", "d"] && !library.hasMore)
    }

    @Test func addingKeepsWhatWasLoaded() async throws {
        let (stub, library) = await setUp()
        await library.loadMore()
        stub.setLink(.success(AddedBookmark(bookmark: saved("n", crawl: nil, tagging: nil), alreadyExisted: false)))
        stub.setPage(.success(page(["n", "a", "b"], next: "b")))
        try await library.add(URL(string: "https://example.test/n")!)
        await waitUntil { stub.recorded.count == 3 && library.phase == .loaded }
        #expect(library.bookmarks.map(\.id) == ["n", "a", "b", "c", "d", "e"])
    }

    /// Asked for by hand, it starts over, but the one being read stays open.
    @Test func reloadingStartsOverAndKeepsTheChosenOne() async {
        let (_, library) = await setUp()
        await library.loadMore()
        library.selectedBookmarkID = "e"
        await library.load()
        #expect(library.bookmarks.count == 3 && library.nextCursor == "c")
        #expect(library.selectedBookmark?.id == "e")
        await library.delete(bookmark("e"))
        #expect(library.selectedBookmark == nil)
    }
}

@MainActor
@Suite struct SearchTests {
    private func page(_ ids: [String], next: String? = nil) -> Page<Bookmark> {
        Page(items: ids.map { bookmark($0) }, nextCursor: next)
    }

    /// a b c and then d e; "map" finds m1 m2 and then m3, "fold" finds f.
    private func setUp() async -> (LibraryStub, Library) {
        let stub = LibraryStub(page: .success(threePage))
        stub.setPage(.success(page(["d", "e"])), after: "c")
        stub.setPage(page(["m1", "m2"], next: "m"), for: "search map")
        stub.setPage(.success(page(["m3"])), after: "m")
        stub.setPage(page(["f"]), for: "search fold")
        stub.setPage(page([]), for: "search nothing")
        let library = Library(client: stub)
        await library.load()
        return (stub, library)
    }

    @Test func resultsTakeTheListsPlaceAndGoOn() async {
        let (stub, library) = await setUp()
        await library.search("  map ")
        #expect(library.bookmarks.map(\.id) == ["m1", "m2"])
        #expect(library.title == "Results" && library.count == nil)
        await library.loadMore()
        #expect(library.bookmarks.map(\.id) == ["m1", "m2", "m3"] && library.count == 3)
        #expect(stub.recorded.suffix(2) == [Request(cursor: nil, limit: 50, query: "map"), Request(cursor: "m", limit: 50, query: "map")])
    }

    @Test func endingItGoesBackToTheListAsItWas() async {
        let (_, library) = await setUp()
        await library.loadMore()
        await library.search("map")
        await library.search("fold")
        library.selectedBookmarkID = "f"
        await library.search("")
        #expect(library.bookmarks.map(\.id) == ["a", "b", "c", "d", "e"])
        #expect(library.title == "All bookmarks" && library.query.isEmpty && library.listedQuery.isEmpty)
        #expect(library.selectedBookmark?.id == "f", "The result being read stays open")
    }

    @Test func theRowsStayUntilTheResultsArrive() async {
        let (stub, library) = await setUp()
        library.selectedBookmarkID = "b"
        stub.holdNextCall()
        let search = Task { await library.search("map") }
        await stub.waitUntilCalled()
        #expect(library.bookmarks.count == 3 && library.title == "All bookmarks" && library.query == "map")
        stub.release()
        await search.value
        #expect(library.bookmarks.map(\.id) == ["m1", "m2"])
        #expect(library.selectedBookmark?.id == "b")
    }

    /// Typed on before the answer came, and then taken back.
    @Test func aSearchGivenUpCanBeAskedForAgain() async {
        let (stub, library) = await setUp()
        stub.holdNextCall()
        let first = Task { await library.search("map") }
        await stub.waitUntilCalled()
        first.cancel()
        stub.release()
        await first.value
        #expect(library.bookmarks.count == 3)
        await library.search("map")
        #expect(library.bookmarks.map(\.id) == ["m1", "m2"])
        let asked = stub.recorded.count
        await library.search("map ")
        #expect(stub.recorded.count == asked)
    }

    @Test func aFailureDoesNotPassOldRowsForResults() async {
        let (stub, library) = await setUp()
        stub.setPage(.failure(.unreachable))
        await library.search("unknown")
        #expect(library.phase == .failed(.unreachable) && library.bookmarks.isEmpty)
        stub.setPage(.success(threePage))
        await library.search("")
        #expect(library.bookmarks.count == 3 && library.phase == .loaded)
    }

    @Test func nothingFoundIsNoFailure() async {
        let (_, library) = await setUp()
        await library.search("nothing")
        #expect(library.bookmarks.isEmpty && library.phase == .loaded && library.count == 0)
    }

    @Test func choosingAListEndsIt() async {
        let (stub, library) = await setUp()
        await library.search("map")
        stub.setPage(page(["x"]), for: "l1")
        library.selection = .list("l1")
        #expect(library.query.isEmpty && library.bookmarks.isEmpty)
        await library.load()
        #expect(library.bookmarks.map(\.id) == ["x"] && library.title == "Projects")
    }

    @Test func addingALinkEndsIt() async throws {
        let (stub, library) = await setUp()
        await library.search("map")
        stub.setLink(.success(AddedBookmark(bookmark: saved("n", crawl: nil, tagging: nil), alreadyExisted: false)))
        stub.setPage(.success(page(["n", "a", "b"], next: "b")))
        try await library.add(URL(string: "https://example.test/n")!)
        #expect(library.query.isEmpty && library.bookmarks.map(\.id) == ["n"])
        await waitUntil { library.phase == .loaded }
        #expect(library.bookmarks.map(\.id) == ["n", "a", "b"] && library.selectedBookmark?.id == "n")
    }

    @Test func deletingAResultKeepsTheResults() async {
        let (_, library) = await setUp()
        await library.search("map")
        await library.delete(bookmark("m1"))
        #expect(library.bookmarks.map(\.id) == ["m2"] && library.listedQuery == "map")
        await library.search("")
        #expect(library.bookmarks.map(\.id) == ["a", "b", "c"])
    }
}

@MainActor
@Suite struct MarkTests {
    private func setUp() async -> (LibraryStub, Library) {
        let stub = LibraryStub(page: .success(threePage))
        let library = Library(client: stub)
        await library.load()
        return (stub, library)
    }

    private func find(_ id: String, _ library: Library) -> Bookmark { library.bookmarks.first { $0.id == id }! }

    @Test func theirListsAskForThem() async {
        let (stub, library) = await setUp()
        library.selection = .favourites
        await library.load()
        #expect(stub.recorded.last == Request(cursor: nil, limit: 50, archived: nil, favourited: true))
        #expect(library.title == "Favourites" && library.count == 7)
        library.selection = .archive
        await library.load()
        #expect(stub.recorded.last == Request(cursor: nil, limit: 50, archived: true, favourited: nil))
        #expect(library.title == "Archive" && library.count == 15)
    }

    @Test func aFavouriteStaysInItsPlace() async {
        let (stub, library) = await setUp()
        library.selectedBookmarkID = "b"
        stub.duringChange = { [library] in await MainActor.run { #expect(library.selectedBookmark?.favourited == true) } }
        await library.setFavourite(find("b", library), true)
        #expect(stub.changes == ["b": [BookmarkChange(favourited: true)]])
        #expect(library.bookmarks.map(\.id) == ["a", "b", "c"] && find("b", library).favourited)
        #expect(library.favouriteCount == 8 && library.total == 105)
        // Already one.
        await library.setFavourite(find("b", library), true)
        #expect(stub.changes["b"]?.count == 1)
    }

    @Test func anArchivedOneLeavesAllAndStaysOpen() async {
        let (stub, library) = await setUp()
        library.selectedBookmarkID = "b"
        await library.setArchived(find("b", library), true)
        #expect(stub.changes == ["b": [BookmarkChange(archived: true)]])
        #expect(library.bookmarks.map(\.id) == ["a", "c"])
        #expect(library.total == 104 && library.archivedCount == 16)
        let open = library.selectedBookmark
        #expect(open?.id == "b" && open?.archived == true)
        // And back, from where it is open.
        if let open { await library.setArchived(open, false) }
        #expect(library.selectedBookmark?.archived == false && library.total == 105)
    }

    @Test func aListKeepsItsArchivedOnes() async {
        let (stub, library) = await setUp()
        stub.setPage(threePage, for: "l1")
        library.selection = .list("l1")
        await library.load()
        await library.setArchived(find("b", library), true)
        #expect(library.bookmarks.count == 3 && find("b", library).archived)
    }

    @Test func aRefusalPutsItBack() async {
        let (stub, library) = await setUp()
        stub.setChangeError(.unauthorized)
        await library.setArchived(find("b", library), true)
        #expect(library.bookmarks.map(\.id) == ["a", "b", "c"] && !find("b", library).archived)
        #expect(library.total == 105 && library.archivedCount == 15)
        #expect(library.actionFailure?.heading.hasSuffix("” wasn't archived.") == true)
        #expect(library.actionFailure?.message == "This API key isn't allowed to change bookmarks.")
        stub.setChangeError(nil)
        await library.setArchived(find("b", library), true)
        #expect(library.bookmarks.count == 2)
    }

    /// A list asked for just before still has the bookmark as it was.
    @Test func aLoadUnderwayDoesNotBringItBack() async {
        let (stub, library) = await setUp()
        let b = find("b", library)
        stub.holdNextCall()
        let load = Task { await library.load() }
        await stub.waitUntilCalled()
        stub.setPage(.success(Page(items: [bookmark("a"), bookmark("c")], nextCursor: nil)))
        await library.setArchived(b, true)
        stub.release()
        await load.value
        #expect(library.bookmarks.map(\.id) == ["a", "c"] && library.phase == .loaded)
    }

    @Test func archivingAResultKeepsItThereButNotInAll() async {
        let (stub, library) = await setUp()
        stub.setPage(Page(items: [bookmark("b")], nextCursor: nil), for: "search map")
        await library.search("map")
        await library.setArchived(find("b", library), true)
        #expect(library.bookmarks.map(\.id) == ["b"])
        stub.setPage(.success(Page(items: [bookmark("a"), bookmark("c")], nextCursor: "c")))
        await library.search("")
        #expect(library.bookmarks.map(\.id) == ["a", "c"])
    }
}

@MainActor @Suite struct LinkSaverTests {
    private let address = URL(string: "https://example.com/shared")!

    private func setUp() -> (LibraryStub, LinkSaver, () -> Int) {
        let stub = LibraryStub()
        stub.setLink(.success(AddedBookmark(bookmark: saved(), alreadyExisted: false)))
        let count = Count()
        return (stub, LinkSaver(client: stub, saved: { count.value += 1 }), { count.value })
    }
    private final class Count { var value = 0 }

    @Test func theListsAreTheSidebars() async {
        let (stub, saver, _) = setUp()
        await saver.loadLists()
        let library = Library(client: stub)
        await library.load()
        #expect(saver.lists.map(\.list.id) == library.manualLists.map(\.list.id))
        #expect(saver.lists.map(\.depth) == library.manualLists.map(\.depth) && saver.lists.count == 3)
    }

    @Test func aLinkIsSavedAndPutInItsList() async throws {
        let (stub, saver, told) = setUp()
        try await saver.add(address, to: nil)
        #expect(stub.links == [address] && stub.filed.isEmpty && told() == 1)
        try await saver.add(address, to: "l1")
        #expect(stub.filed == ["new>l1"] && told() == 2)
    }

    /// The app is told whenever something was saved, and only then.
    @Test func failuresSayWhatWasSaved() async {
        let (stub, saver, told) = setUp()
        stub.setListError(.unreachable)
        await #expect { try await saver.add(address, to: "l1") } throws: {
            guard case .list(let result, .unreachable)? = $0 as? AddFailure else { return false }
            return result.bookmark.id == "new"
        }
        #expect(told() == 1)
        stub.setLink(.failure(.unreachable))
        await #expect(throws: AddFailure.link(.unreachable)) { try await saver.add(address, to: nil) }
        #expect(told() == 1)
    }

    @Test func theAppHearsOfIt() async {
        let times = SavedElsewhere.times()
        SavedElsewhere.post()
        var heard = false
        for await _ in times { heard = true; break }
        #expect(heard)
    }
}
