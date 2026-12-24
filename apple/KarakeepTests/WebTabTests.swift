import AppKit
import KarakeepKit
import SwiftUI
import Testing
import WebKit
@testable import Karakeep

/// Answers page loads with its own HTML, and notes what was asked for. An address it doesn't know goes to a port where
/// nothing listens on this Mac.
@MainActor final class StubSite {
    var pages: [String: String] = [:]
    private(set) var loads: [String] = []
    private(set) var webViews: [WKWebView] = []

    nonisolated static let dead = URL(string: "http://127.0.0.1:59998/")!

    init(_ pages: [String: String] = [:]) { self.pages = pages }

    nonisolated var source: WebSource {
        WebSource(dataStore: { .nonPersistent() }, load: { webView, request in
            let address = request.url?.absoluteString ?? ""
            self.loads.append(address)
            if !self.webViews.contains(where: { $0 === webView }) { self.webViews.append(webView) }
            guard let html = self.pages[address] else { return webView.load(URLRequest(url: Self.dead)) }
            return webView.loadSimulatedRequest(request, responseHTML: "<!doctype html><html><body>\(html)</body></html>")
        })
    }

    func forget() { webViews = [] }
}

/// The preview stub with chosen highlights, some of them held back until released.
private final class HighlightsAPI: KarakeepAPI, @unchecked Sendable {
    private let base = PreviewAPI(result: .success(User(id: "u", name: "T")))
    private let lock = NSLock()
    private var answers: [Bookmark.ID: Result<[Highlight], KarakeepError>]
    private var held: Set<Bookmark.ID>
    private var _asked: [Bookmark.ID] = []
    var asked: [Bookmark.ID] { lock.withLock { _asked } }

    init(_ answers: [Bookmark.ID: Result<[Highlight], KarakeepError>] = [:], holding held: Set<Bookmark.ID> = []) {
        self.answers = answers
        self.held = held
    }

    func release(_ id: Bookmark.ID) { lock.withLock { _ = held.remove(id) } }

    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] {
        lock.withLock { _asked.append(id) }
        // Deaf to cancellation, like a reply that was already on its way.
        while lock.withLock({ held.contains(id) }) { await Task.detached { try? await Task.sleep(for: .milliseconds(20)) }.value }
        return try lock.withLock { answers[id] ?? .success([]) }.get()
    }

    func pdfData(id: String) async throws(KarakeepError) -> Data { throw .server(status: 404) }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight { throw .server(status: 404) }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        throw .server(status: 404)
    }
    func deleteHighlight(id: String) async throws(KarakeepError) {}
    func me() async throws(KarakeepError) -> User { try await base.me() }
    func stats() async throws(KarakeepError) -> UserStats { try await base.stats() }
    func lists() async throws(KarakeepError) -> [BookmarkList] { try await base.lists() }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { try await base.tags() }
    func assetData(id: String) async throws(KarakeepError) -> Data { try await base.assetData(id: id) }
    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        try await base.bookmarks(cursor: cursor, limit: limit, archived: archived, favourited: favourited)
    }
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        try await base.bookmarks(inList: id, cursor: cursor, limit: limit)
    }
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        try await base.bookmarks(withTag: id, cursor: cursor, limit: limit)
    }
}

private final class CountingDetails: LinkDetailsProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var _asked: [Bookmark.ID] = []
    var asked: [Bookmark.ID] { lock.withLock { _asked } }
    func details(for bookmark: Bookmark) async -> LinkDetails? {
        lock.withLock { _asked.append(bookmark.id) }
        return nil
    }
}

@MainActor func wait(_ what: String, seconds: Double = 8, until done: () async throws -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(seconds)
    while ContinuousClock.now < end {
        if try await done() { return }
        try await Task.sleep(for: .milliseconds(20))
    }
    Issue.record("timed out: \(what)")
    throw CancellationError()
}

@MainActor private func painted(_ webView: WKWebView) async throws -> [String] {
    try await webView.callAsyncJavaScript(
        "return [...CSS.highlights].filter(([n]) => !n.includes('note')).flatMap(([, h]) => [...h].map((r) => r.toString()))",
        arguments: [:], contentWorld: PageMarks.world) as? [String] ?? []
}

@MainActor private func isMarked(_ page: BrowserPage) async throws -> Bool { try await painted(page.webView) == ["Some words"] }

private func highlight(_ text: String, id: String = "h", bookmark: String = "b", note: String? = nil) -> Highlight {
    Highlight(id: id, bookmarkId: bookmark, startOffset: 0, endOffset: text.count, text: text, note: note)
}

// MARK: One page

@MainActor @Suite struct BrowserPageTests {
    private static let home = "https://example.test/home"

    private func open(_ html: String, others: [String: String] = [:], highlights: [Highlight] = [highlight("Some words")])
        async throws -> (BrowserPage, StubSite) {
        let site = StubSite(others.merging([Self.home: html]) { $1 })
        let page = BrowserPage(url: URL(string: Self.home)!, source: site.source)
        page.highlights = highlights
        page.loadBookmark()
        try await wait("load") { page.isBookmarkPage && !page.isLoading }
        return (page, site)
    }

    private func run(_ script: String, in page: BrowserPage) async throws {
        _ = try await page.webView.callAsyncJavaScript(script, arguments: [:], contentWorld: .page)
    }

    @Test func highlightsCanComeAfterThePage() async throws {
        let (page, _) = try await open("<p>Some words</p>", highlights: [])
        #expect(try await painted(page.webView).isEmpty)
        page.highlights = [highlight("Some words"), highlight("Gone", id: "2")]
        try await wait("mark") { try await isMarked(page) }
        page.highlights = []
        try await wait("clear") { try await painted(page.webView).isEmpty }
    }

    /// The pane shows until then, so there is no white flash.
    @Test func theFirstPaintIsNoticed() async throws {
        let site = StubSite([Self.home: "<p>Some words</p>"])
        let page = BrowserPage(url: URL(string: Self.home)!, source: site.source)
        #expect(!page.hasPainted)
        page.loadBookmark()
        try await wait("paint") { page.hasPainted }
    }

    @Test func newWindowLinksOpenHereAndAreNotTheBookmark() async throws {
        let other = "https://example.test/other"
        let (page, site) = try await open("<p>Some words</p><a id=link target=_blank href='/other'>x</a>",
                                          others: [other: "<p>Some words</p>"])
        try await wait("mark") { try await isMarked(page) }
        try await run("document.getElementById('link').click()", in: page)
        try await wait("other page") { page.url?.path() == "/other" && !page.isLoading }
        #expect(site.loads == [Self.home, other])
        #expect(!page.isBookmarkPage)
        try await wait("clear") { try await painted(page.webView).isEmpty }
        #expect(page.canGoBack)
    }

    @Test func otherSchemesAndUnaskedWindowsGoNowhere() async throws {
        let (page, site) = try await open("<p>Some words</p><a id=mail href='mailto:a@example.test'>x</a>")
        try await run("document.getElementById('mail').click()", in: page)
        try await run("location.href = 'karakeep-test://x'", in: page)
        try await page.webView.evaluateJavaScript("setTimeout(() => window.open('https://example.test/ad'), 10); 1")
        try await Task.sleep(for: .milliseconds(400))
        #expect(site.loads == [Self.home])
        #expect(page.failure == nil)
        #expect(page.isBookmarkPage)
    }

    @Test func inPageNavigation() async throws {
        let (page, _) = try await open("<p>Some words</p>")
        try await wait("mark") { try await isMarked(page) }
        page.receive(.touched)
        // Tidying its own address, or jumping to a heading: still the bookmark's page.
        try await run("history.replaceState({}, '', '/tidy'); location.hash = 'part'", in: page)
        try await Task.sleep(for: .milliseconds(300))
        #expect(page.isBookmarkPage)
        #expect(try await isMarked(page))
        // A script-drawn page change.
        try await run("history.pushState({}, '', '/elsewhere')", in: page)
        try await wait("left") { !page.isBookmarkPage }
        try await wait("cleared") { try await painted(page.webView).isEmpty }
        try await run("history.back()", in: page)
        try await wait("back") { page.isBookmarkPage ? try await isMarked(page) : false }
    }

    /// Before the reader does anything, a page that moves on by itself is still arriving.
    @Test func scriptedMoveWhileArrivingIsARedirect() async throws {
        let (page, _) = try await open("<p>Some words</p>")
        try await run("history.pushState({}, '', '/home/overview')", in: page)
        try await Task.sleep(for: .milliseconds(300))
        #expect(page.isBookmarkPage)
    }

    @Test func aFailedPageCanBeTriedAgain() async throws {
        let site = StubSite()
        let page = BrowserPage(url: URL(string: Self.home)!, source: site.source)
        page.loadBookmark()
        try await wait("failure") { page.failure != nil }
        #expect(page.failure?.reason == .cannotConnect)
        #expect(!page.canDismissFailure)
        site.pages[Self.home] = "<p>Some words</p>"
        page.retry()
        try await wait("load") { page.isBookmarkPage }
        #expect(page.failure == nil)
        #expect(site.loads == [Self.home, Self.home])
    }

    @Test func aFailedLinkKeepsThePageUnderneath() async throws {
        let (page, _) = try await open("<p>Some words</p><a id=link href='\(StubSite.dead)'>x</a>")
        try await wait("mark") { try await isMarked(page) }
        try await run("document.getElementById('link').click()", in: page)
        try await wait("failure") { page.failure != nil }
        #expect(page.failure == WebFailure(.cannotConnect, url: StubSite.dead))
        #expect(page.canDismissFailure)
        page.goBack()
        #expect(page.failure == nil && page.isBookmarkPage)
        #expect(try await isMarked(page))
    }

    @Test func aStoppedOrReplacedLoadIsNoFailure() async throws {
        let (page, site) = try await open("<p>Some words</p>")
        site.pages["https://example.test/b"] = "<p>b</p>"
        _ = page.webView.load(URLRequest(url: StubSite.dead))
        page.loadBookmark()
        try await Task.sleep(for: .milliseconds(500))
        #expect(page.failure == nil)
        page.loadBookmark()
        page.webView.stopLoading()
        try await Task.sleep(for: .milliseconds(300))
        #expect(page.failure == nil)
    }

    @Test func aCrashIsShown() async throws {
        let (page, _) = try await open("<p>Some words</p>")
        // `LiveSiteTests` kills the real process.
        page.webViewWebContentProcessDidTerminate(page.webView)
        #expect(page.failure?.reason == .crashed)
        #expect(!page.canDismissFailure)
    }

    @Test func staleAnswersAreDropped() async throws {
        let (page, _) = try await open("<p>Some words</p>", highlights: [highlight("Some words", note: " Why \n")])
        try await wait("mark") { try await isMarked(page) }
        page.receive(.note(token: 0, id: "h", box: CGRect(x: 0, y: 0, width: 5, height: 5)))
        #expect(page.openNote == nil)
        // Nor does a note open where the page isn't.
        for token in 1...9 { page.receive(.note(token: token, id: "h", box: CGRect(x: 9_000, y: 9_000, width: 5, height: 5))) }
        #expect(page.openNote == nil)
    }

    /// A real click on a noted mark opens its note; scrolling closes it.
    @Test(arguments: [0.0, 52]) func clickingAMarkShowsItsNote(inset: Double) async throws {
        let (page, _) = try await open("<p style='margin:0;height:3000px;font:24px/40px Courier'>Some words</p>",
                                       highlights: [highlight("Some words", note: " Why \n")])
        try await wait("mark") { try await isMarked(page) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        page.webView.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        // As under the window's toolbar.
        page.webView.obscuredContentInsets = NSEdgeInsets(top: inset, left: 0, bottom: 0, right: 0)
        window.contentView = page.webView
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(300))
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            // 60 from the left, 28 from the top, where the first line is.
            let event = try #require(NSEvent.mouseEvent(
                with: kind, location: NSPoint(x: 60, y: 400 - 28 - inset), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            if kind == .leftMouseDown { page.webView.mouseDown(with: event) } else { page.webView.mouseUp(with: event) }
        }
        try await wait("note") { page.openNote != nil }
        let note = try #require(page.openNote)
        #expect(note.text == "Why")
        #expect(note.box.contains(CGPoint(x: 60, y: 28 + inset)), "\(note.box)")
        try await run("window.scrollTo(0, 200)", in: page)
        try await wait("closed") { page.openNote == nil }
    }

    /// Only web content is let off App Transport Security.
    @Test func theAppsOwnRequestsStayStrict() async {
        await #expect { try await URLSession.shared.data(from: URL(string: "http://example.test/")!) } throws: {
            ($0 as? URLError)?.code == .appTransportSecurityRequiresSecureConnection
        }
    }
}

// MARK: The detail pane

@MainActor @Suite struct DetailTabTests {
    private let defaults: UserDefaults

    init() {
        let name = "karakeep.tests.tab.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: name)!
    }

    private func show(_ library: Library, _ site: StubSite, details: CountingDetails = CountingDetails()) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: DetailView(library: library)
            .environment(\.webSource, site.source)
            .environment(\.linkDetails, details)
            .defaultAppStorage(defaults))
        host.sizingOptions = []
        host.sceneBridgingOptions = .all
        window.contentViewController = host
        window.setContentSize(NSSize(width: 700, height: 600))
        window.orderBack(nil)
        return window
    }

    private func picker(in window: NSWindow) -> NSSegmentedControl? {
        func find(_ view: NSView) -> NSSegmentedControl? {
            (view as? NSSegmentedControl) ?? view.subviews.lazy.compactMap(find).first
        }
        // The tabs are in the window's toolbar.
        return window.contentView?.superview.flatMap(find)
    }

    private func address(_ bookmark: Bookmark) -> String { bookmark.webURL!.absoluteString }

    @Test func onlyWebLinksAndPDFsHaveTabs() async throws {
        let library = PreviewSession.makeLibrary()
        await library.load()
        let window = show(library, StubSite())
        defer { window.close() }
        for bookmark in PreviewBookmarks.all {
            library.selectedBookmarkID = bookmark.id
            let second = bookmark.webURL != nil ? "Web" : bookmark.kind == .pdf ? "PDF" : nil
            func isRight() -> Bool { picker(in: window)?.label(forSegment: 1) == second }
            try await wait("tabs for \(bookmark.id)") { isRight() }
            // And it stays that way.
            try await Task.sleep(for: .milliseconds(150))
            #expect(isRight(), "\(bookmark.id)")
        }
    }

    @Test func detailsNeverLoadsThePageAndWebIsRemembered() async throws {
        let api = HighlightsAPI()
        let library = Library(client: api)
        await library.load()
        let site = StubSite([address(PreviewBookmarks.link): "a", address(PreviewBookmarks.article): "b"])
        let details = CountingDetails()
        let window = show(library, site, details: details)
        defer { window.close() }

        library.selectedBookmarkID = PreviewBookmarks.link.id
        try await wait("tabs") { picker(in: window) != nil }
        try await wait("link details") { details.asked == ["b1"] }
        #expect(site.loads.isEmpty && api.asked.isEmpty)

        defaults.set("web", forKey: DetailTab.storageKey)
        try await wait("web") { site.loads == [address(PreviewBookmarks.link)] && api.asked == ["b1"] }

        // No tabs on a note, and the choice is kept for the next link.
        library.selectedBookmarkID = PreviewBookmarks.note.id
        try await wait("note") { picker(in: window) == nil }
        #expect(defaults.string(forKey: DetailTab.storageKey) == "web")
        library.selectedBookmarkID = PreviewBookmarks.article.id
        try await wait("next link") { site.loads.count == 2 }
        #expect(site.loads.last == address(PreviewBookmarks.article))
        // The note's details were shown, but no link's were while Web was chosen.
        #expect(details.asked == ["b1", "b2"])

        try await wait("Web chosen") { picker(in: window)?.selectedSegment == 1 }
        let webView = try #require(site.webViews.last)
        #expect(!webView.isHiddenOrHasHiddenAncestor)

        // Behind Details the page waits, out of sight, and is there again without another load.
        defaults.set("details", forKey: DetailTab.storageKey)
        try await wait("details") { details.asked.last == "b4" && webView.isHidden }
        defaults.set("web", forKey: DetailTab.storageKey)
        try await wait("web again") { !webView.isHidden && webView.window != nil }
        #expect(site.loads.count == 2 && site.webViews.count == 2)
    }

    @Test func leavingClosesThePage() async throws {
        let library = PreviewSession.makeLibrary()
        await library.load()
        defaults.set("web", forKey: DetailTab.storageKey)
        let site = StubSite([address(PreviewBookmarks.link): "a"])
        let window = show(library, site)
        defer { window.close() }
        library.selectedBookmarkID = PreviewBookmarks.link.id
        try await wait("web") { site.webViews.count == 1 }
        weak let webView = site.webViews.first
        site.forget()
        try await Task.sleep(for: .milliseconds(300))
        #expect(webView != nil)
        // Also when it was behind Details.
        defaults.set("details", forKey: DetailTab.storageKey)
        try await wait("hidden") { webView?.isHidden == true }
        library.selectedBookmarkID = PreviewBookmarks.note.id
        try await wait("release") { webView == nil }
    }

    /// Highlights for a bookmark that was left must not land on the next one.
    @Test func lateHighlightsStayWithTheirBookmark() async throws {
        let (first, second) = (PreviewBookmarks.link, PreviewBookmarks.article)
        let api = HighlightsAPI([first.id: .success([highlight("Shared words", bookmark: first.id)]),
                                 second.id: .success([highlight("Other words", bookmark: second.id)])], holding: [first.id])
        let library = Library(client: api)
        await library.load()
        defaults.set("web", forKey: DetailTab.storageKey)
        let html = "<p>Shared words. Other words.</p>"
        let site = StubSite([address(first): html, address(second): html])
        let window = show(library, site)
        defer { window.close() }
        library.selectedBookmarkID = first.id
        try await wait("first") { api.asked == [first.id] }
        library.selectedBookmarkID = second.id
        try await wait("second") { site.webViews.count == 2 }
        api.release(first.id)
        try await wait("marks") { try await painted(site.webViews[1]) == ["Other words"] }
        try await Task.sleep(for: .milliseconds(300))
        #expect(try await painted(site.webViews[1]) == ["Other words"])
    }
}
