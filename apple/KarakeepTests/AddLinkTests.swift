import AppKit
import KarakeepKit
import SwiftUI
import Testing
@testable import Karakeep

private func link(_ id: String) -> Bookmark {
    Bookmark(id: id, createdAt: .now, title: id, content: .link(LinkContent(url: URL(string: "https://example.com/\(id)")!)))
}

/// A library of three links and one tag, which takes a fourth.
private final class SavingAPI: KarakeepAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var all = [link("a"), link("b"), link("c")]
    private var _pages = 0
    /// Whether the new one shows in the server's page, as an old bookmark far down would not.
    let listsIt: Bool
    let existed: Bool

    init(listsIt: Bool = true, existed: Bool = false) {
        self.listsIt = listsIt
        self.existed = existed
    }

    var pages: Int { lock.withLock { _pages } }

    func addLink(_ url: URL) async throws(KarakeepError) -> AddedBookmark {
        if listsIt { lock.withLock { all.insert(link("new"), at: 0) } }
        return AddedBookmark(bookmark: link("new"), alreadyExisted: existed)
    }
    func assetData(id: String) async throws(KarakeepError) -> Data { Data() }
    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] { [] }
    func pdfData(id: String) async throws(KarakeepError) -> Data { throw .server(status: 404) }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight { throw .server(status: 404) }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        throw .server(status: 404)
    }
    func deleteHighlight(id: String) async throws(KarakeepError) {}
    func me() async throws(KarakeepError) -> User { User(id: "u", name: "T", email: nil) }
    func stats() async throws(KarakeepError) -> UserStats {
        UserStats(numBookmarks: 3, numFavorites: 0, numArchived: 0, numTags: 1, numLists: 0, numHighlights: 0)
    }
    func lists() async throws(KarakeepError) -> [BookmarkList] { [BookmarkList(id: "l1", name: "Reading")] }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { [KarakeepKit.Tag(id: "t1", name: "paper")] }
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> { page() }
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: [link("b")], nextCursor: nil)
    }
    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        page()
    }
    private func page() -> Page<Bookmark> {
        lock.withLock { _pages += 1; return Page(items: all, nextCursor: nil) }
    }
}

/// Notes which pages were asked for.
private final class Pages: LinkDetailsProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var _asked: [String] = []
    private let answer: LinkDetails?
    var asked: [String] { lock.withLock { _asked } }

    init(_ answer: LinkDetails? = nil) { self.answer = answer }

    func details(for bookmark: Bookmark) async -> LinkDetails? {
        lock.withLock { _asked.append(bookmark.webURL?.absoluteString ?? "") }
        return answer
    }
}

/// As `SignedInLibrary` shows it, with the library in reach.
private struct Signed: View {
    let library: Library

    var body: some View {
        LibraryView(library: library).task(id: library.selection) { await library.load() }
    }
}

@MainActor @Suite struct AddLinkAppTests {
    @Test(arguments: [false, true])
    func oneEditorSavesTheCurrentInterpretation(multiple: Bool) async throws {
        let library = PreviewSession.makeLibrary()
        await library.load()
        let pages = Pages(LinkDetails(title: "A paper"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 576, height: 620),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let sheet = AddBookmarkSheet(library: library).environment(\.linkDetails, pages)
        window.contentView = NSHostingView(rootView: sheet)
        window.orderBack(nil)
        defer { window.close() }

        try await wait { window.contentView.flatMap(editor(in:)) != nil }
        let body = try #require(window.contentView.flatMap(editor(in:)))
        window.makeFirstResponder(body)
        let linkSize = try #require(body.font?.pointSize)
        let end = NSRange(location: NSNotFound, length: 0)
        body.insertText("A note", replacementRange: end)
        try await wait { (body.font?.pointSize ?? 0) < linkSize }
        let noteSize = try #require(body.font?.pointSize)
        body.insertText("", replacementRange: NSRange(location: 0, length: body.string.utf16.count))
        try await wait { body.font?.pointSize == linkSize }
        body.insertText("https://example.com", replacementRange: end)
        try await wait { window.contentView.flatMap(titleField(in:))?.stringValue == "A paper" }
        #expect(body.font?.pointSize == linkSize)
        body.insertNewline(nil)
        body.insertText("Read this paper", replacementRange: end)
        if multiple {
            body.insertNewline(nil)
            body.insertText("https://example.org", replacementRange: end)
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(body.font?.pointSize == noteSize)
        #expect(window.contentView.flatMap(titleField(in:))?.stringValue == (multiple ? "" : "A paper"))
        #expect(library.added == nil)
        #expect(pages.asked == ["https://example.com"])
        let save = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: 36))
        #expect(window.performKeyEquivalent(with: save))
        try await wait { library.added != nil }
        if multiple {
            let text = "https://example.com\nRead this paper\nhttps://example.org"
            #expect(library.selectedBookmark?.content == .text(TextContent(text: text)))
        } else {
            #expect(library.selectedBookmark?.webURL?.absoluteString == "https://example.com")
            #expect(library.selectedBookmark?.note == "Read this paper")
        }
    }

    @Test func theSheetRenders() async throws {
        let library = PreviewSession.makeLibrary()
        await library.load()
        for failure in [nil, AddFailure.link(.unauthorized)] {
            let host = NSHostingView(rootView: AddBookmarkSheet(library: library, text: "example.com", failure: failure))
            let size = host.fittingSize
            #expect(size.width == 576 && size.height > 500 && size.height < 660)
        }
    }

    /// A pasted link's page is asked at once, one being typed only after a pause.
    @Test func typingAnAddressDebouncesTheLookup() async throws {
        let library = Library(client: SavingAPI())
        await library.load()
        let pages = Pages(LinkDetails(title: "Page title"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 576, height: 620),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: AddBookmarkSheet(library: library).environment(\.linkDetails, pages))
        window.orderBack(nil)
        defer { window.close() }
        // Focus is only given by itself in a window in use, which a test must not take from the person at the Mac.
        try await wait { window.contentView.flatMap(editor(in:)) != nil }
        let editor = try #require(window.contentView.flatMap(editor(in:)))
        window.makeFirstResponder(editor)
        func type(_ text: String) { editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }

        type("https://example.com/new")
        try await Task.sleep(for: .milliseconds(400))
        #expect(pages.asked == ["https://example.com/new"])
        let title = try #require(window.contentView.flatMap(titleField(in:)))
        try await wait { title.stringValue == "Page title" }
        window.makeFirstResponder(title)
        let fieldEditor = try #require(title.currentEditor() as? NSTextView)
        fieldEditor.insertText("My title", replacementRange: NSRange(location: 0, length: fieldEditor.string.utf16.count))
        window.makeFirstResponder(editor)
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        type("s")
        try await Task.sleep(for: .milliseconds(300))
        #expect(pages.asked.count == 1)
        try await wait { pages.asked.last == "https://example.com/news" }

        #expect(library.added == nil)
        #expect(title.stringValue == "My title")
        #expect(editor.string == "https://example.com/news")
    }

    @Test func aPageWithoutATitleGivesAPostsWords() async {
        let papers = Library(client: SavingAPI()).papers
        let title: @MainActor (ArxivID) async -> String? = { await papers.title(of: $0) }
        let url = URL(string: "https://example.com/new")!
        let titled = await LinkedPage.found(url, by: Pages(LinkDetails(title: "T", post: PostDetails(text: "words"))), paperTitle: title)
        #expect(titled.title == "T")
        let post = await LinkedPage.found(url, by: Pages(LinkDetails(post: PostDetails(author: "A", text: "words"))), paperTitle: title)
        #expect(post.title == "words")
        let nothing = await LinkedPage.found(url, by: nil, paperTitle: title)
        #expect(nothing.title == nil && nothing.icon == nil)
    }

    /// The list must not clear the choice while its rows are on the way, or when the page leaves the row out.
    @Test(arguments: [(true, false), (false, true)])
    func addingFromATagKeepsTheNewOneChosen(listsIt: Bool, existed: Bool) async throws {
        let api = SavingAPI(listsIt: listsIt, existed: existed)
        let library = Library(client: api)
        let defaults = try #require(UserDefaults(suiteName: "karakeep.tests.add"))
        defaults.removePersistentDomain(forName: "karakeep.tests.add")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Signed(library: library).defaultAppStorage(defaults))
        window.orderBack(nil)
        defer { window.close() }

        try await wait { library.phase == .loaded }
        library.selection = .tag("t1")
        try await wait { library.phase == .loaded && library.bookmarks.count == 1 }
        library.selectedBookmarkID = "b"
        try await Task.sleep(for: .milliseconds(300))

        try await library.add(URL(string: "https://example.com/new")!)
        try await wait { library.phase == .loaded && library.bookmarks.count >= 3 }
        // Time for the list to have its say.
        try await Task.sleep(for: .milliseconds(500))
        #expect(library.selection == .all)
        #expect(library.selectedBookmarkID == "new")
        #expect(library.selectedBookmark?.id == "new")
        #expect((library.alreadySaved == "new") == existed)
        // And the table itself shows it chosen, at the top.
        if listsIt { #expect(try table(in: window, rows: library.bookmarks.count).selectedRow == 0) }

        // In All already: the row goes to the top, and stays chosen after the reload.
        library.selectedBookmarkID = "c"
        try await Task.sleep(for: .milliseconds(200))
        let pages = api.pages
        try await library.add(URL(string: "https://example.com/new")!)
        try await wait { api.pages > pages && library.phase == .loaded }
        try await Task.sleep(for: .milliseconds(500))
        #expect(library.selectedBookmarkID == "new")
        #expect((library.alreadySaved == "new") == existed)
    }

    /// The bookmarks' table, told from the sidebar's by how many rows it has.
    private func table(in window: NSWindow, rows: Int) throws -> NSTableView {
        func tables(in view: NSView) -> [NSTableView] {
            ((view as? NSTableView).map { [$0] } ?? []) + view.subviews.flatMap { tables(in: $0) }
        }
        return try #require(window.contentView.map { tables(in: $0) }?.first { $0.numberOfRows == rows })
    }

    private func editor(in view: NSView) -> NSTextView? {
        if let field = view as? NSTextView, field.isEditable { return field }
        return view.subviews.lazy.compactMap { editor(in: $0) }.first
    }

    private func titleField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap { titleField(in: $0) }.first
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        #expect(condition())
    }
}
