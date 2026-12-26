import AppKit
import KarakeepKit
import SwiftUI
import Testing
import WebKit
@testable import Karakeep

private let link = WebLink(bookmarkID: "b3", url: URL(string: "https://example.test/essay")!)

private func stored(_ text: String, _ id: String, _ color: HighlightColor = .yellow, _ note: String? = nil) -> Highlight {
    Highlight(id: id, bookmarkId: "b3", startOffset: 0, endOffset: text.count, color: color, text: text, note: note)
}

/// The Web tab in a window, on its own HTML, saving to a stand-in server.
@MainActor private struct WebWindow {
    let api: PDFAPI
    let reader: WebReader
    let view: AnnotatedWebView
    let window: NSWindow
    var page: BrowserPage { reader.page! }
    var web: WKWebView { page.webView }

    init(_ html: String, highlights: [Highlight] = [], width: CGFloat = 1000, shelf: ReaderShelf = ReaderShelf(),
         appearance: NSAppearance.Name = .aqua) async throws {
        let api = PDFAPI(highlights: highlights)
        let library = Library(client: api)
        let site = StubSite([link.url.absoluteString: html])
        let tab = WebTab(link: link, library: library, shelf: shelf, isActive: true)
            .environment(\.webSource, site.source)
            .background(Color.kk.paperRaised)
        let host = NSHostingView(rootView: tab)
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 600), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.setContentSize(NSSize(width: width, height: 600))
        window.orderBack(nil)
        func find(_ view: NSView) -> AnnotatedWebView? { view as? AnnotatedWebView ?? view.subviews.lazy.compactMap(find).first }
        try await wait("view") { find(host) != nil }
        self.api = api
        self.window = window
        view = try #require(find(host))
        reader = try #require(shelf.webReaders[link])
        let page = try #require(reader.page)
        try await wait("page") { page.isBookmarkPage && !page.isLoading && page.hasPainted }
        try await wait("highlights") { reader.marks.count == highlights.count }
    }

    func run(_ script: String) async throws -> Any? {
        try await web.callAsyncJavaScript(script, arguments: [:], contentWorld: .page)
    }

    /// Selects words as the reader would: in one text node, wherever it is.
    func select(_ words: String) async throws {
        _ = try await run("""
            const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT)
            while (walker.nextNode()) {
              const at = walker.currentNode.data.indexOf('\(words)')
              if (at < 0) continue
              getSelection().setBaseAndExtent(walker.currentNode, at, walker.currentNode, at + \(words.count))
              return
            }
            """)
        try await wait("selection") { reader.hasSelection }
    }

    /// Where the page is, in the view: the middle of the first box of some words.
    func point(of words: String) async throws -> CGPoint {
        let found = try await run("""
            const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT)
            while (walker.nextNode()) {
              const at = walker.currentNode.data.indexOf('\(words)')
              if (at < 0) continue
              const range = document.createRange()
              range.setStart(walker.currentNode, at)
              range.setEnd(walker.currentNode, at + \(words.count))
              const box = range.getClientRects()[0]
              return [box.x + box.width / 2, box.y + box.height / 2]
            }
            """) as? [Double]
        let point = try #require(found)
        let insets = web.obscuredContentInsets
        return CGPoint(x: point[0] + insets.left, y: point[1] + insets.top)
    }

    func click(_ point: CGPoint) throws {
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: kind, location: web.convert(CGPoint(x: point.x, y: web.isFlipped ? point.y : web.bounds.height - point.y), to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            if kind == .leftMouseDown { web.mouseDown(with: event) } else { web.mouseUp(with: event) }
        }
    }

    /// The marks painted, as "yellow-light: text".
    func painted() async throws -> [String] {
        try await web.callAsyncJavaScript("""
            return [...CSS.highlights].map(([name, ranges]) =>
              name.replace('karakeep-', '') + ': ' + [...ranges].map((r) => r.toString()).join('|')).sort()
            """, arguments: [:], contentWorld: PageMarks.world) as? [String] ?? []
    }

    /// The dots on the page: whose, whether hidden, and where in the view.
    func dots() async throws -> [(id: String, hidden: Bool, box: CGRect)] {
        let found = try await web.callAsyncJavaScript(
            "return karakeepMarks.dots().map((d) => [d.id, d.hidden, d.box.x, d.box.y, d.box.width, d.box.height])",
            arguments: [:], contentWorld: PageMarks.world) as? [[Any]] ?? []
        let insets = web.obscuredContentInsets
        return found.compactMap { dot in
            let n = dot.dropFirst(2).compactMap { $0 as? Double }
            guard let id = dot[0] as? String, let hidden = dot[1] as? Bool, n.count == 4 else { return nil }
            return (id, hidden, CGRect(x: n[0] + insets.left, y: n[1] + insets.top, width: n[2], height: n[3]))
        }
    }

    /// Where every word of the page is, and how tall it is: the same whatever is noted.
    func layout() async throws -> String {
        try await run("""
            return JSON.stringify([innerWidth, scrollX, scrollY, document.documentElement.scrollWidth, document.documentElement.scrollHeight,
              document.body.innerHTML, ...[...document.querySelectorAll('body *')].map((e) => { const b = e.getBoundingClientRect()
              return [b.x, b.y, b.width, b.height] })])
            """) as? String ?? ""
    }

    var shown: NoteOverlay.Shown? { view.card.shown }
}

private let essay = """
    <style>body{margin:0;font:18px/30px Georgia;background:#fff;color:#222} main{max-width:620px;margin:0 auto;padding:40px 24px}</style>
    <main><h1>On keeping paper</h1>
    <p>Grain runs the way the fibres settled as the sheet was formed, and a fold along the grain is clean where a fold across it cracks.</p>
    <p>Store sheets flat, out of the sun and away from damp walls. A <a href="#x">linked phrase</a> sits here, and then the line ends far right.</p>
    <p>Paper takes up water from the air and grows across the grain more than along it, which is why a poster ripples on a wet day.</p>
    <p style="height:1800px">Much further down there is only a little more.</p></main>
    """

private extension AnnotatedWebView {
    /// As the page says when the pointer comes to a mark or its dot.
    func page(pointsAt id: String?) { card.pointed(at: id) }
}

@MainActor @Suite(.serialized) struct WebNoteTests {
    @Test func aSelectionIsHighlightedAndSaved() async throws {
        let tab = try await WebWindow(essay)
        defer { tab.window.close() }
        #expect(!tab.reader.canHighlight)
        try await tab.select("fold along the grain")
        try await wait("toolbar") { tab.reader.selectionBox != nil }
        let box = try #require(tab.reader.selectionBox)
        #expect(box.insetBy(dx: -2, dy: -2).contains(try await tab.point(of: "fold along the grain")))
        tab.api.hold()
        tab.reader.highlightSelection(.green)
        try await wait("pending") { try await tab.painted() == ["pending-light: fold along the grain"] }
        #expect(!tab.reader.canHighlight && tab.reader.selectionBox == nil)
        tab.api.release()
        try await wait("saved") { try await tab.painted() == ["green-light: fold along the grain"] }
        let saved = try #require(tab.api.highlights.first)
        #expect(saved.color == .green && saved.text == "fold along the grain" && saved.note == nil)
        #expect(saved.endOffset - saved.startOffset == 20)
        #expect(saved.prefix?.hasSuffix("formed, and a ") == true && saved.suffix?.hasPrefix(" is clean") == true)
        // The same words again only change its colour.
        try await tab.select("fold along the grain")
        tab.reader.highlightSelection(.blue)
        try await wait("blue") { tab.api.highlights.map(\.color) == [.blue] }
    }

    /// On iPad: a finger is wider than a dot, and marked words are for it too.
    @Test func aTapFindsTheDotNearestItOrTheWords() async throws {
        let tab = try await WebWindow(essay, highlights: [stored("fold along the grain", "noted", .yellow, "A note"),
                                                          stored("sun and away", "plain", .blue)])
        defer { tab.window.close() }
        try await wait("dot") { try await tab.dots().contains { $0.id == "noted" && !$0.hidden } }
        func tapped(_ script: String) async throws -> String? {
            try await tab.web.callAsyncJavaScript("""
                const box = karakeepMarks.dots().find((d) => d.id === 'noted').box
                const x = box.x + box.width / 2, y = box.y + box.height / 2
                return \(script)
                """, arguments: [:], contentWorld: PageMarks.world) as? String
        }
        #expect(try await tapped("karakeepMarks.tapAt(x, y)") == "noted")
        #expect(try await tapped("karakeepMarks.tapAt(x + 12, y - 16)") == "noted")
        #expect(try await tapped("karakeepMarks.tapAt(x + 30, y - 30)") == nil)
        let words = try await tab.point(of: "sun and away"), insets = tab.web.obscuredContentInsets
        #expect(try await tapped("karakeepMarks.tapAt(\(words.x - insets.left), \(words.y - insets.top))") == "plain")
        let link = try await tab.point(of: "linked phrase")
        #expect(try await tapped("karakeepMarks.tapAt(\(link.x - insets.left), \(link.y - insets.top))") == nil)
    }

    /// The whole of it, from the selection to the dot, without the page moving by a point.
    @Test func aNoteNeverMovesThePage() async throws {
        let tab = try await WebWindow(essay)
        defer { tab.window.close() }
        _ = try await tab.run("window.scrollTo(0, 40)")
        let before = try await tab.layout()
        try await tab.select("damp walls")
        tab.reader.highlightSelection(note: true)
        try await wait("editor") { tab.shown?.isOpen == true }
        #expect(try await tab.layout() == before)
        tab.reader.draft = "The cellar is out."
        tab.reader.saveNote()
        try await wait("note saved") { tab.api.highlights.first?.note == "The cellar is out." }
        try await wait("put away") { tab.shown == nil }
        try await wait("dot") { try await tab.dots().count == 1 }
        #expect(try await tab.layout() == before)
        let dot = try await tab.dots()[0], words = try await tab.point(of: "damp walls")
        // After the words, at their upper corner.
        #expect(!dot.hidden && dot.box.midX > words.x && dot.box.midY < words.y && dot.box.midY > words.y - 24)
        #expect(try await tab.painted() == ["yellow-light: damp walls"])
        #expect(tab.web.frame == tab.view.bounds)
    }

    /// Pointing shows the note, leaving puts it away, and going from the dot to the note keeps it.
    @Test func pointingShowsTheNote() async throws {
        let tab = try await WebWindow(essay, highlights: [stored("damp walls", "h", .red, "Why"), stored("wet day", "bare")])
        defer { tab.window.close() }
        try await wait("dot") { try await tab.dots().map(\.id) == ["h"] }
        tab.view.page(pointsAt: "h")
        try await wait("shown") { tab.shown?.note == "Why" && tab.shown?.isOpen == false }
        #expect(tab.reader.openID == nil)
        // Off the dot, and onto the note in time.
        tab.view.page(pointsAt: nil)
        tab.view.card.pointedAt(true)
        try await Task.sleep(for: .milliseconds(500))
        #expect(tab.shown != nil)
        tab.view.card.pointedAt(false)
        try await wait("gone") { tab.shown == nil }
        // One without a note has none to show.
        tab.view.page(pointsAt: "bare")
        try await Task.sleep(for: .milliseconds(400))
        #expect(tab.shown == nil)
        // A press on the note opens it.
        tab.view.page(pointsAt: "h")
        try await wait("shown again") { tab.shown != nil }
        tab.view.card.press()
        try await wait("open") { tab.shown?.isOpen == true && tab.reader.openID == "h" }
    }

    @Test func aClickOnTheDotOpensIt() async throws {
        let tab = try await WebWindow(essay, highlights: [stored("damp walls", "h", .red, "Why")])
        defer { tab.window.close() }
        try await wait("dot") { try await tab.dots().first?.hidden == false }
        let box = try await tab.dots()[0].box
        try tab.click(CGPoint(x: box.midX, y: box.midY))
        try await wait("open") { tab.reader.openID == "h" && tab.shown?.isOpen == true }
        // The page heard nothing it could act on, and the words are not under the note.
        let words = try await tab.point(of: "damp walls")
        #expect(!tab.view.card.frame.contains(words) && tab.view.bounds.contains(tab.view.card.frame))
    }

    /// The page scrolls with a note open, and dot and note go with the words.
    @Test func thePageScrollsWithANoteOpen() async throws {
        let tab = try await WebWindow(essay, highlights: [stored("damp walls", "h", .red, "Why")])
        defer { tab.window.close() }
        try await wait("dot") { try await tab.dots().count == 1 }
        tab.reader.openNote("h")
        try await wait("open") { tab.shown?.isOpen == true }
        try await Task.sleep(for: .milliseconds(300))
        let card = tab.view.card.frame.minY, dot = try await tab.dots()[0].box.minY
        _ = try await tab.run("window.scrollTo(0, 60)")
        try await wait("moved") { abs(tab.view.card.frame.minY - card + 60) <= 1.5 }
        #expect(abs(try await tab.dots()[0].box.minY - dot + 60) <= 1.5)
        #expect(tab.reader.openID == "h")
    }

    /// Narrow panes, words at the right edge, and words at the foot of the pane.
    @Test(arguments: [320.0, 480, 1000]) func theNoteStaysInThePane(width: Double) async throws {
        let html = "<body style='margin:0;font:18px/30px Georgia'><p style='text-align:right;margin:0'>far right</p><p style='position:absolute;top:540px'>low down</p>"
        let tab = try await WebWindow(html, highlights: [stored("far right", "r", .red, "R"), stored("low down", "l", .red, "L")], width: width)
        defer { tab.window.close() }
        try await wait("dots") { try await tab.dots().count == 2 }
        #expect(try await tab.run("return document.documentElement.scrollWidth <= innerWidth") as? Bool == true)
        for (id, words) in [("r", "far right"), ("l", "low down")] {
            tab.reader.openNote(id)
            try await wait("open \(id)") { tab.shown?.id == id }
            try await Task.sleep(for: .milliseconds(200))
            #expect(tab.view.bounds.contains(tab.view.card.frame), "\(id) \(tab.view.card.frame)")
            #expect(!tab.view.card.frame.contains(try await tab.point(of: words)))
        }
    }

    /// Not over a fixed header, nor outside the box its words scroll in.
    @Test func aDotIsHiddenWithItsWords() async throws {
        let html = """
            <body style="margin:0;height:3000px"><header style="position:fixed;top:0;left:0;right:0;height:60px;background:#fff">Top</header>
            <p style="margin:100px 0 40px">Under the header</p>
            <div id=box style="height:80px;overflow:auto">In a box<p style="height:600px">More</p></div>
            """
        let tab = try await WebWindow(html, highlights: [stored("Under the header", "u", .red, "U"), stored("In a box", "b", .red, "B")])
        defer { tab.window.close() }
        func hidden() async throws -> [String] { try await tab.dots().filter(\.hidden).map(\.id).sorted() }
        try await wait("both") { let none = try await hidden().isEmpty; return try await tab.dots().count == 2 && none }
        _ = try await tab.run("box.scrollTop = 200")
        try await wait("box") { try await hidden() == ["b"] }
        _ = try await tab.run("box.scrollTop = 0; window.scrollTo(0, 80)")
        try await wait("header") { try await hidden() == ["u"] }
    }

    /// Marks that end at the same word have a dot each.
    @Test func dotsDoNotCoverEachOther() async throws {
        let tab = try await WebWindow(essay, highlights: [stored("away from damp walls", "a", .red, "A"), stored("damp walls", "b", .blue, "B")])
        defer { tab.window.close() }
        try await wait("dots") { try await tab.dots().count == 2 }
        let dots = try await tab.dots()
        #expect(abs(dots[0].box.midX - dots[1].box.midX) >= 12)
    }

    /// Clicking a mark opens it, elsewhere closes and saves it, and a link in a mark is still a link.
    @Test func clicks() async throws {
        let tab = try await WebWindow(essay, highlights: [stored("fibres settled", "h"), stored("linked phrase", "l")])
        defer { tab.window.close() }
        try await wait("marks") { try await tab.painted().first?.contains("fibres") == true }
        try tab.click(try await tab.point(of: "fibres settled"))
        try await wait("opened") { tab.reader.openID == "h" }
        try await wait("editor") { tab.shown?.isOpen == true }
        tab.reader.draft = "Typed"
        try tab.click(try await tab.point(of: "poster ripples"))
        try await wait("saved") { tab.reader.openID == nil && tab.api.highlights.first { $0.id == "h" }?.note == "Typed" }
        try await Task.sleep(for: .milliseconds(300))
        try tab.click(try await tab.point(of: "linked phrase"))
        try await wait("followed") { tab.page.url?.fragment() == "x" }
        #expect(tab.reader.openID == nil)
    }

    @Test func deletingUnmarks() async throws {
        let tab = try await WebWindow(essay, highlights: [stored("damp walls", "h", .red, "Why")])
        defer { tab.window.close() }
        try await wait("dot") { try await tab.dots().count == 1 }
        tab.reader.openNote("h")
        try await wait("open") { tab.shown != nil }
        tab.reader.delete("h")
        try await wait("gone") {
            let left = try await tab.painted().count + tab.dots().count
            return left == 0 && tab.shown == nil && tab.api.highlights.isEmpty
        }
        #expect(try await tab.run("return document.querySelector('karakeep-notes') === null") as? Bool == true)
    }

    /// The words chosen are the ones marked, though they are there more than once.
    @Test func aRepeatedPhraseIsMarkedWhereItWasChosen() async throws {
        let tab = try await WebWindow("<p id=a>Same words</p><p id=b>Same words</p><p id=c>Same words</p>")
        defer { tab.window.close() }
        _ = try await tab.run("getSelection().selectAllChildren(b)")
        try await wait("selection") { tab.reader.hasSelection }
        tab.reader.highlightSelection()
        try await wait("saved") { tab.api.highlights.count == 1 }
        try await wait("mark") { try await tab.painted() == ["yellow-light: Same words"] }
        let id = try await tab.web.callAsyncJavaScript("""
            return [...CSS.highlights.get('karakeep-yellow-light')].map((r) => r.startContainer.parentElement.id).join()
            """, arguments: [:], contentWorld: PageMarks.world) as? String
        #expect(id == "b")
    }

    @Test func anotherPageOffersNothing() async throws {
        let tab = try await WebWindow(essay)
        defer { tab.window.close() }
        try await tab.select("damp walls")
        tab.page.receive(.touched)
        _ = try await tab.run("history.pushState({}, '', '/elsewhere')")
        try await wait("left") { !tab.page.isBookmarkPage }
        #expect(!tab.reader.hasSelection && tab.reader.selectionBox == nil)
        tab.page.receive(.selection(CGRect(x: 10, y: 10, width: 10, height: 10)))
        #expect(!tab.reader.canHighlight)
    }

    @Test func aFailedSaveOutlivesTheTab() async throws {
        let shelf = ReaderShelf()
        let tab = try await WebWindow(essay, shelf: shelf)
        tab.api.fail(.unreachable)
        try await tab.select("damp walls")
        tab.reader.highlightSelection(.red)
        try await wait("failed") { tab.reader.failed.count == 1 }
        let reader = tab.reader
        tab.window.contentView = nil
        tab.window.close()
        shelf.leave(reader)
        #expect(shelf.webReaders[link] === reader)
        tab.api.fail(nil)
        reader.retry(reader.failed[0].id)
        try await wait("saved") { tab.api.highlights.count == 1 && !reader.hasUnsaved }
        shelf.leave(reader)
        #expect(shelf.webReaders.isEmpty)
    }

    @Test func theMenuOffersIt() async throws {
        let tab = try await WebWindow(essay)
        defer { tab.window.close() }
        let menu = NSMenu()
        tab.page.webView.addToMenu(menu)
        #expect(menu.items.isEmpty)
        try await tab.select("damp walls")
        tab.page.webView.addToMenu(menu)
        #expect(menu.items.prefix(2).map(\.title) == ["Highlight", "Add Note"])
    }
}

/// Pictures of the Web tab for looking at, made only when asked, with `TEST_RUNNER_WEB_SHOTS=1`. As for the PDF tab, they are
/// attached to the test results.
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["WEB_SHOTS"] != nil))
struct WebNoteSnapshotTests {
    private static let noted = [
        stored("Grain runs", "a", .yellow, "Check this on the walking map."),
        stored("cracks", "b", .red, "Seen on the poster."),
        stored("damp walls", "c", .green, "The cellar is out, then. Ask about the loft before the spring, and about the shelf over the stairs."),
        stored("grows across the grain more than along it", "d", .blue),
        stored("wet day", "e", .blue, "Like today."),
    ]

    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua], [1100.0, 760, 460])
    func shots(appearance: NSAppearance.Name, width: Double) async throws {
        let dark = appearance == .darkAqua
        let html = dark ? essay.replacingOccurrences(of: "#fff;color:#222", with: "#16181c;color:#ddd") : essay
        let name = "\(dark ? "dark" : "light")-\(Int(width))"
        let tab = try await WebWindow(html, highlights: Self.noted, width: width, appearance: appearance)
        defer { tab.window.close() }
        try await wait("dots") { try await !tab.dots().isEmpty }
        try await snapshot(tab, "\(name)-1-notes")
        tab.view.page(pointsAt: "c")
        try await wait("peek") { tab.shown != nil }
        try await snapshot(tab, "\(name)-2-pointed")
        tab.reader.openNote("c")
        try await snapshot(tab, "\(name)-3-open")
        tab.reader.closeNote(save: false)
        try await tab.select("Store sheets flat")
        try await wait("toolbar") { tab.reader.selectionBox != nil }
        try await snapshot(tab, "\(name)-4-toolbar")
    }

    private func snapshot(_ tab: WebWindow, _ name: String) async throws {
        // Long enough for the page to be laid out again and drawn; there is nothing to ask.
        try await Task.sleep(for: .milliseconds(600))
        let host = try #require(tab.window.contentView)
        // The first picture has WebKit draw the page here, which the second then has.
        _ = try await tab.web.takeSnapshot(configuration: nil)
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        Attachment.record(try #require(image.representation(using: .png, properties: [:])), named: "\(name).png")
    }
}
