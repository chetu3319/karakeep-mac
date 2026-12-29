import Foundation
import Testing
@testable import KarakeepKit

/// A server that remembers, and can be told to refuse or to wait.
private final class Server: KarakeepAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var books: [Bookmark]
    private var known: [KarakeepKit.Tag] = [Tag(id: "t1", name: "design", numBookmarks: 3), Tag(id: "t2", name: "paper", numBookmarks: 1)]
    private var members: [String: Set<String>] = ["a": ["l1"]]
    private var _log: [String] = []
    private var _refusal: KarakeepError?

    init(_ books: [Bookmark]) { self.books = books }

    var log: [String] { lock.withLock { _log } }
    func refuse(_ error: KarakeepError?) { lock.withLock { _refusal = error } }
    /// Runs before each write is answered.
    var during: (@Sendable () async -> Void)?

    private func write(_ what: String, _ change: () -> Void) async throws(KarakeepError) {
        lock.withLock { _log.append(what) }
        await during?()
        if let error = lock.withLock({ _refusal }) { throw error }
        lock.withLock { change() }
    }

    private func put(_ id: String, _ change: (Bookmark) -> Bookmark) {
        books = books.map { $0.id == id ? change($0) : $0 }
    }

    func updateBookmark(id: String, _ change: BookmarkChange) async throws(KarakeepError) {
        if change.title != nil || change.text != nil {
            return try await write("text \(change.title ?? "-")|\(change.text ?? "-")") {
                put(id) { old in
                    guard var now = NoteText(old) else { return old }
                    now.title = change.title ?? now.title
                    now.text = change.text ?? now.text
                    return old.with(now)
                }
            }
        }
        try await write("note \(change.note ?? "-")") { put(id) { $0.with(note: change.note) } }
    }

    func addTag(_ tag: TagChoice, toBookmark id: String) async throws(KarakeepError) -> String? {
        try await write("+\(tag)") {
            let ref: TagRef
            switch tag {
            case .id(let id): ref = TagRef(id: id, name: known.first { $0.id == id }!.name)
            case .name(let name):
                ref = TagRef(id: "new-\(name)", name: name)
                known.append(Tag(id: ref.id, name: name, numBookmarks: 1))
            }
            put(id) { $0.with(tags: $0.tags + [ref]) }
        }
        if case .name(let name) = tag { return "new-\(name)" }
        return nil
    }

    func removeTag(_ tag: TagChoice, fromBookmark id: String) async throws(KarakeepError) {
        try await write("-\(tag)") { put(id) { $0.with(tags: $0.tags.filter { tag != .id($0.id) && tag != .name($0.name) }) } }
    }

    func lists(ofBookmark id: String) async throws(KarakeepError) -> [BookmarkList] {
        let all = try await lists()
        return lock.withLock { all.filter { members[id, default: []].contains($0.id) } }
    }

    func addBookmark(id: String, toList list: String) async throws(KarakeepError) {
        try await write("\(id)>\(list)") { members[id, default: []].insert(list) }
    }

    func removeBookmark(id: String, fromList list: String) async throws(KarakeepError) {
        try await write("\(id)<\(list)") { members[id]?.remove(list) }
    }

    func lists() async throws(KarakeepError) -> [BookmarkList] {
        [BookmarkList(id: "l1", name: "Reading"), BookmarkList(id: "l2", name: "Workshop"),
         BookmarkList(id: "l3", name: "Theirs", userRole: "viewer"), BookmarkList(id: "l4", name: "Smart", type: "smart", query: "is:fav")]
    }

    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { lock.withLock { known } }

    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: lock.withLock { books }, nextCursor: nil)
    }
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: lock.withLock { books.filter { members[$0.id, default: []].contains(id) } }, nextCursor: nil)
    }
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: lock.withLock { books.filter { $0.tags.contains { $0.id == id } } }, nextCursor: nil)
    }

    func stats() async throws(KarakeepError) -> UserStats {
        UserStats(numBookmarks: 2, numFavorites: 0, numArchived: 0, numTags: 2, numLists: 4, numHighlights: 0)
    }
    func me() async throws(KarakeepError) -> User { User(id: "u", name: "U") }
    func assetData(id: String) async throws(KarakeepError) -> Data { Data() }
    func pdfData(id: String) async throws(KarakeepError) -> Data { Data() }
    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] { [] }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight { throw .server(status: 404) }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight { throw .server(status: 404) }
    func deleteHighlight(id: String) async throws(KarakeepError) {}
}

private let design = TagRef(id: "t1", name: "design"), paper = TagRef(id: "t2", name: "paper")

@MainActor
@Suite struct EditTests {
    private func setUp(_ selection: SidebarItem = .all) async -> (Server, Library) {
        func book(_ id: String, tags: [TagRef] = [], note: String? = nil) -> Bookmark {
            Bookmark(id: id, createdAt: .now, title: id.uppercased(), note: note, tags: tags, content: .text(TextContent(text: "x")))
        }
        let server = Server([book("a", tags: [design], note: "Old"), book("b")])
        let library = Library(client: server)
        library.selection = selection
        await library.load()
        library.selectedBookmarkID = "a"
        return (server, library)
    }

    private func open(_ library: Library) -> Bookmark { library.selectedBookmark! }

    // MARK: Note

    private func setUpText(title: String? = nil) async -> (Server, Library) {
        let server = Server([Bookmark(id: "n", createdAt: .now, title: title, content: .text(TextContent(text: "First\n\n  Second")))])
        let library = Library(client: server)
        await library.load()
        library.selectedBookmarkID = "n"
        return (server, library)
    }

    @Test func aNotesWordsAndTitleAreChanged() async throws {
        let (server, library) = await setUpText()
        let note = try #require(library.selectedBookmark)
        await library.setText(note, NoteText(title: "  Ideas ", text: "First\n\n  Third\n"))
        #expect(library.selectedBookmark?.title == "Ideas")
        #expect(library.bookmarks.first?.content == .text(TextContent(text: "First\n\n  Third\n")))
        // Only what changed is sent, and nothing if nothing did.
        await library.setText(note, NoteText(title: "Ideas", text: "Fourth"))
        await library.setText(note, NoteText(title: "Ideas", text: "Fourth"))
        await library.setText(note, NoteText(title: "", text: "Fourth"))
        #expect(server.log == ["text Ideas|First\n\n  Third\n", "text -|Fourth", "text |-"])
        #expect(library.selectedBookmark?.title == nil && library.selectedBookmark?.displayTitle == "Fourth")
        await library.load()
        #expect(library.bookmarks.first.flatMap(NoteText.init) == NoteText(text: "Fourth"))
    }

    @Test func aNoteIsNeverEmptiedAndALinkHasNoText() async throws {
        let (server, library) = await setUpText()
        await library.setText(try #require(library.selectedBookmark), NoteText(title: "Ideas", text: " \n"))
        await library.setText(Bookmark(id: "x", createdAt: .now, content: .link(LinkContent(url: URL(string: "https://example.com")!))),
                              NoteText(text: "Words"))
        #expect(server.log.isEmpty)
        #expect(library.selectedBookmark.flatMap(NoteText.init) == NoteText(text: "First\n\n  Second"))
    }

    @Test func refusedWordsAreKeptToTryAgain() async throws {
        let (server, library) = await setUpText(title: "Old")
        let note = try #require(library.selectedBookmark)
        server.refuse(.unreachable)
        await library.setText(note, NoteText(title: "New", text: "Rewritten"))
        #expect(library.selectedBookmark == note)
        #expect(library.unsavedText(of: "n") == NoteText(title: "New", text: "Rewritten"))
        #expect(library.actionFailure?.heading == "The changes to “Old” weren't saved.")
        library.discardUnsavedText(of: "n")
        #expect(library.unsavedText(of: "n") == nil)
        server.refuse(nil)
        await library.setText(note, NoteText(title: "New", text: "Rewritten"))
        #expect(library.selectedBookmark?.title == "New" && library.unsavedText(of: "n") == nil)
    }

    @Test func aNoteIsTrimmedSavedAndTakenAway() async {
        let (server, library) = await setUp()
        await library.setNote(open(library), "  New\n\nlines \n")
        #expect(open(library).note == "New\n\nlines")
        await library.setNote(open(library), "New\n\nlines")
        await library.setNote(open(library), " \n")
        #expect(open(library).note == "")
        #expect(server.log == ["note New\n\nlines", "note "])
    }

    @Test func aRefusedNoteIsKeptToTryAgain() async {
        let (server, library) = await setUp()
        server.refuse(.unreachable)
        await library.setNote(open(library), "New")
        #expect(open(library).note == "Old" && library.unsavedNote(of: "a") == "New")
        #expect(library.actionFailure?.heading == "The note on “A” wasn't saved.")
        server.refuse(nil)
        await library.setNote(open(library), "New")
        #expect(open(library).note == "New" && library.unsavedNote(of: "a") == nil)
    }

    // MARK: Tags

    @Test func tagsShowAtOnceAndAreCounted() async {
        let (server, library) = await setUp()
        server.during = { [library] in await MainActor.run { #expect(library.selectedBookmark?.tags == [design, paper]) } }
        await library.addTag(paper, to: open(library))
        // Has it already.
        await library.addTag(paper, to: open(library))
        #expect(library.tags.first { $0.id == "t2" }?.numBookmarks == 2)
        server.during = nil
        await library.removeTag(design, from: open(library))
        #expect(open(library).tags == [paper] && library.tags.first { $0.id == "t1" }?.numBookmarks == 2)
        #expect(server.log == ["+id(\"t2\")", "-id(\"t1\")"])
    }

    @Test func aNewTagGetsTheServersID() async {
        let (server, library) = await setUp()
        await library.addTag(TagRef(named: " #maps ")!, to: open(library))
        #expect(open(library).tags == [design, TagRef(id: "new-maps", name: "maps")])
        #expect(library.tags.contains { $0.id == "new-maps" })
        // The name of one there is means that one.
        await library.addTag(TagRef(named: "paper")!, to: open(library))
        #expect(server.log == ["+name(\"maps\")", "+id(\"t2\")"])
        #expect(TagRef(named: " # ") == nil)
    }

    @Test func aNewTagCanBeTakenAwayBeforeItIsSaved() async {
        let (server, library) = await setUp()
        server.during = { try? await Task.sleep(for: .milliseconds(30)) }
        let maps = TagRef(named: "maps")!
        async let adding: Void = library.addTag(maps, to: open(library))
        while server.log.isEmpty { await Task.yield() }
        await library.removeTag(maps, from: open(library))
        await adding
        #expect(open(library).tags == [design])
        #expect(server.log == ["+name(\"maps\")", "-name(\"maps\")"])
    }

    @Test func quickChangesArriveInOrderAndNoneIsLost() async {
        let (server, library) = await setUp()
        server.during = { try? await Task.sleep(for: .milliseconds(10)) }
        let a = open(library)
        async let one: Void = library.addTag(paper, to: a)
        async let two: Void = library.removeTag(design, from: a)
        async let three: Void = library.setNote(a, "New")
        async let four: Void = library.setFavourite(a, true)
        _ = await (one, two, three, four)
        #expect(server.log.count == 4)
        #expect(open(library).tags == [paper] && open(library).note == "New" && open(library).favourited)
    }

    @Test func aRefusedTagLeavesTheOthersAlone() async {
        let (server, library) = await setUp()
        server.refuse(.server(status: 500))
        await library.removeTag(design, from: open(library))
        #expect(open(library).tags == [design])
        #expect(library.actionFailure?.heading == "The tag “design” wasn't removed from “A”.")
        await library.addTag(paper, to: open(library))
        #expect(open(library).tags == [design] && library.tags.first { $0.id == "t2" }?.numBookmarks == 1)
    }

    @Test func untaggedItLeavesTheTagsListAndStaysOpen() async {
        let (server, library) = await setUp(.tag("t1"))
        #expect(library.bookmarks.map(\.id) == ["a"])
        server.refuse(.unreachable)
        await library.removeTag(design, from: open(library))
        #expect(library.bookmarks.map(\.id) == ["a"])
        server.refuse(nil)
        await library.removeTag(design, from: open(library))
        #expect(library.bookmarks.isEmpty && open(library).id == "a")
        await library.addTag(design, to: open(library))
        #expect(open(library).tags == [design])
    }

    // MARK: Lists

    @Test func listsAreKnownThenChanged() async throws {
        let (server, library) = await setUp()
        let workshop = library.manualLists.first { $0.list.id == "l2" }!.list
        await library.set(open(library), in: workshop, true)
        #expect(library.listIDs(of: "a") == nil && server.log.isEmpty)
        try await library.loadLists(of: "a")
        #expect(library.listIDs(of: "a") == ["l1"])
        await library.set(open(library), in: workshop, true)
        #expect(library.listIDs(of: "a") == ["l1", "l2"])
        server.refuse(.unreachable)
        await library.set(open(library), in: workshop, false)
        #expect(library.listIDs(of: "a") == ["l1", "l2"])
        #expect(library.actionFailure?.heading == "“A” wasn't removed from “Workshop”.")
        #expect(server.log == ["a>l2", "a<l2"])
    }

    @Test func takenOutItLeavesTheListOnScreenAndPutBackItReturns() async throws {
        let (_, library) = await setUp(.list("l1"))
        let reading = library.manualLists.first { $0.list.id == "l1" }!.list
        try await library.loadLists(of: "a")
        await library.set(open(library), in: reading, false)
        #expect(library.bookmarks.isEmpty && open(library).id == "a")
        await library.set(open(library), in: reading, true)
        #expect(library.bookmarks.map(\.id) == ["a"])
    }

    @Test func onlyListsOfYourOwnTakeBookmarks() async {
        let (_, library) = await setUp()
        #expect(library.manualLists.map(\.list.id) == ["l1", "l2"])
    }
}

/// The stub protocol is shared, so these run within the serialized client suite.
extension ClientTests {
    private func client(status: Int = 200, contentType: String = "application/json", body: String = "") throws -> KarakeepClient {
        StubURLProtocol.setHandler { request in
            stubResponse(request.url!, status: status, contentType: contentType, body: Data(body.utf8))
        }
        return KarakeepClient(address: try ServerAddress.parse("https://h"), apiKey: "kk-test-secret", session: .stubbed())
    }

    private func sent() throws -> String {
        let request = try #require(StubURLProtocol.requests.first)
        return "\(request.httpMethod ?? "") \(request.url?.absoluteString ?? "")"
    }

    @Test func addingATagSendsItsIDOrItsName() async throws {
        let client = try client(body: #"{"attached":["t9"]}"#)
        #expect(try await client.addTag(.name("maps"), toBookmark: "b/1") == "t9")
        #expect(try sent() == "POST https://h/api/v1/bookmarks/b%2F1/tags")
        #expect(try sentBody() as NSDictionary == ["tags": [["tagName": "maps"]]])
    }

    @Test func removingATagSendsABody() async throws {
        try await client(body: #"{"detached":["t9"]}"#).removeTag(.id("t9"), fromBookmark: "b1")
        #expect(try sent() == "DELETE https://h/api/v1/bookmarks/b1/tags")
        #expect(try sentBody() as NSDictionary == ["tags": [["tagId": "t9"]]])
    }

    @Test func aBookmarksListsAreRead() async throws {
        let body = #"{"lists":[{"id":"l1","name":"Theirs","icon":"📚","parentId":null,"type":"manual","userRole":"viewer"}]}"#
        let lists = try await client(body: body).lists(ofBookmark: "b1")
        #expect(try sent() == "GET https://h/api/v1/bookmarks/b1/lists")
        #expect(lists.map(\.id) == ["l1"] && lists.first?.takesBookmarks == false)
    }

    @Test func takingOutOfAListHasAnEmptyReply() async throws {
        try await client(status: 204, contentType: "").removeBookmark(id: "b1", fromList: "l 1")
        #expect(try sent() == "DELETE https://h/api/v1/lists/l%201/bookmarks/b1")
    }

    @Test func aTitleTakenAwayIsSentAsNone() async throws {
        try await client(body: "{}").updateBookmark(id: "n", BookmarkChange(title: "", text: " As written\n"))
        #expect(try sentBody() as NSDictionary == ["title": NSNull(), "text": " As written\n"])
    }

    @Test func anEmptyNoteIsSentAndNothingElse() async throws {
        try await client(body: "{}").updateBookmark(id: "b1", BookmarkChange(note: ""))
        #expect(try sentBody() as NSDictionary == ["note": ""])
    }
}
