import AppKit
import KarakeepKit
import Testing
import WebKit
@testable import Karakeep

/// Runs `PageMarks.js` in a real web view on local HTML. Nothing here touches the network.
@MainActor private final class MarkedPage: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let web: WKWebView
    private(set) var messages: [PageMarks.Message] = []
    private var finished = false

    init(_ html: String, dark: Bool = false) async throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(PageMarks.script)
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 700, height: 500), configuration: configuration)
        super.init()
        configuration.userContentController.add(self, contentWorld: PageMarks.world, name: PageMarks.handlerName)
        web.navigationDelegate = self
        web.loadSimulatedRequest(URLRequest(url: URL(string: "https://example.test/page")!),
                                 responseHTML: "<!doctype html><html><body>\(html)</body></html>")
        try await wait("load") { self.finished }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished = true }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let message = PageMarks.Message(message.body), ![.ready, .painted].contains(message) { messages.append(message) }
    }

    func apply(_ highlights: [Highlight], token: Int = 1) async throws {
        _ = try await web.callAsyncJavaScript(PageMarks.applyBody, arguments: PageMarks.arguments(token: token, items: highlights.map(PageMarks.Item.init), open: nil),
                                              contentWorld: PageMarks.world)
    }

    /// How many highlights are on the page.
    func found() async throws -> Int? { try await run("return karakeepMarks.found()") as? Int }

    /// The marks on the page as "yellow-light: text|text", sorted, read from what WebKit paints.
    func marks() async throws -> [String] {
        try await run("""
            return [...CSS.highlights].map(([name, ranges]) =>
              name.replace('karakeep-', '') + ': ' + [...ranges].map((r) => r.toString()).join('|')).sort()
            """) as? [String] ?? []
    }

    func run(_ body: String) async throws -> Any? {
        try await web.callAsyncJavaScript(body, arguments: [:], contentWorld: PageMarks.world)
    }
    /// In the page's own world.
    func page(_ body: String) async throws -> Any? {
        try await web.callAsyncJavaScript(body, arguments: [:], contentWorld: .page)
    }
}

private func mark(_ text: String?, id: String = "h", at start: Int = 0, color: HighlightColor = .yellow,
                  note: String? = nil, prefix: String? = nil, suffix: String? = nil) -> Highlight {
    Highlight(id: id, bookmarkId: "b", startOffset: start, endOffset: start + (text?.count ?? 0), color: color,
              text: text, note: note, prefix: prefix, suffix: suffix)
}

extension PageMarks.Item {
    init(_ highlight: Highlight) { self.init(HighlightKeeper.Mark(highlight), at: nil) }
}

@MainActor @Suite struct PageMarksTests {
    @Test(arguments: [
        ("plain", "<p>One quiet line here.</p>", "quiet line", "quiet line"),
        ("curly quotes and dashes", "<p>She said “it’s late” – and left…</p>", "\"it's late\" - and left...", "“it’s late” – and left…"),
        ("whitespace", "<p>One\n      quiet&nbsp;&nbsp;line</p>", "One quiet line", "One\n      quiet\u{a0}\u{a0}line"),
        ("quote with line breaks", "<p>One quiet line</p>", " One\n\tquiet\nline ", "One quiet line"),
        ("ligature", "<p>A ﬁne ﬂat page</p>", "fine flat", "ﬁne ﬂat"),
        ("soft hyphen", "<p>hyphen&shy;ated words</p>", "hyphenated", "hyphen\u{ad}ated"),
        ("case", "<p>LOUD HEADING</p>", "Loud heading", "LOUD HEADING"),
        ("across elements", "<p>Some <b>bold <i>and</i></b> plain</p>", "Some bold and plain", "Some |bold |and| plain"),
        ("across blocks, saved with a break", "<p>First.</p><p>Second.</p>", "First.\nSecond.", "First.|Second."),
        ("across blocks, saved without", "<p>First.</p>\n<p>Second.</p>", "First.Second.", "First.|Second."),
        ("break element", "<p>One<br>two</p>", "One two", "One|two"),
        ("edited ending", "<p>The opening of this sentence stayed as it was, then it changed.</p>",
         "The opening of this sentence stayed as it was, but ended so.", "The opening of this sentence stayed as it was,"),
        ("hidden copy", "<p style='display:none'>Twice here</p><p><b>Twice</b> here</p>", "Twice here", "Twice| here"),
        ("skips scripts", "<script>var a = 'Only once'</script><p><i>Only</i> once</p>", "Only once", "Only| once"),
        ("markup is text", "<p>use &lt;b&gt;x&lt;/b&gt; here</p>", "use <b>x</b>", "use <b>x</b>"),
    ]) func places(name: String, html: String, quote: String, painted: String) async throws {
        let page = try await MarkedPage(html)
        try await page.apply([mark(quote)])
        #expect(try await page.marks() == ["yellow-light: \(painted)"], "\(name)")
    }

    /// Which paragraph got the mark.
    private func markedID(_ page: MarkedPage, _ name: String = "karakeep-yellow-light") async throws -> [String] {
        try await page.run("""
            return [...(CSS.highlights.get('\(name)') ?? [])].map((r) => r.startContainer.parentElement.closest('[id]').id)
            """) as? [String] ?? []
    }

    @Test func offsetsChooseBetweenRepeats() async throws {
        let filler = String(repeating: "filler words ", count: 20)
        let page = try await MarkedPage("<p id=a>Same words</p><p>\(filler)</p><p id=b>Same words</p><p>\(filler)</p><p id=c>Same words</p>")
        try await page.apply([mark("Same words", at: 285)])
        #expect(try await markedID(page) == ["b"])
        try await page.apply([mark("Same words", at: 560)])
        #expect(try await markedID(page) == ["c"])
    }

    /// The saved copy has no menu above the article, so its offsets run short of the page's.
    @Test func offsetsAllowForWhatThePageAdds() async throws {
        let menu = String(repeating: "menu item ", count: 40)
        let filler = String(repeating: "filler words ", count: 20)
        let page = try await MarkedPage("""
            <nav>\(menu)<b id=menu>Same words</b></nav>
            <article><p id=first>Same words</p><p>\(filler)</p><p id=second>Same words</p><p id=only>An unrepeated line</p></article>
            """)
        try await page.apply([mark("Same words", at: 0)])
        #expect(try await markedID(page) == ["first"])
        // With no article to go by, an unrepeated highlight shows how far the page is off.
        _ = try await page.page("const a = document.querySelector('article'); a.replaceWith(...a.childNodes)")
        try await page.apply([mark("Same words", id: "x", at: 270), mark("An unrepeated line", id: "y", at: 280, color: .blue)])
        #expect(try await markedID(page) == ["second"])
    }

    @Test func missingTextIsLeftOut() async throws {
        let page = try await MarkedPage("<p>One. Two.</p>")
        try await page.apply([mark("One.", id: "1"), mark("Two.", id: "2"), mark("Three, not here", id: "3"),
                              mark(nil, id: "4")])
        #expect(try await page.marks() == ["yellow-light: One.|Two."])
        #expect(try await page.found() == 2)
    }

    @Test func lateTextIsFound() async throws {
        let page = try await MarkedPage("<div id=root></div>")
        try await page.apply([mark("Late words")])
        #expect(try await page.found() == 0)
        _ = try await page.page("setTimeout(() => { root.innerHTML = '<p>Late <b>words</b></p>' }, 300)")
        try await wait("late text") { try await page.found() == 1 }
        #expect(try await page.marks() == ["yellow-light: Late |words"])
        // Drawn again by the page: the mark follows the new text.
        _ = try await page.page("root.innerHTML = '<p>Late words</p>'")
        try await Task.sleep(for: .milliseconds(700))
        #expect(try await page.marks() == ["yellow-light: Late words"])
        _ = try await page.page("root.innerHTML = ''")
        try await wait("gone") { try await page.found() == 0 }
    }

    @Test func marksDoNotSetThemselvesOff() async throws {
        let page = try await MarkedPage("<p id=p>Some words</p>")
        let before = try await page.page("return document.head.outerHTML + document.body.outerHTML") as? String
        try await page.apply([mark("Some words", note: "n"), mark("absent", id: "2")])
        try await Task.sleep(for: .milliseconds(500))
        let passes = try await page.run("return karakeepMarks.passes()") as? Int
        try await Task.sleep(for: .seconds(1.5))
        #expect(try await page.run("return karakeepMarks.passes()") as? Int == passes)
        // All that is added is one element, beside the page's own.
        #expect(try await page.page("return document.head.outerHTML + document.body.outerHTML") as? String == before)
        #expect(try await page.page("return document.documentElement.lastElementChild.outerHTML") as? String
                == "<karakeep-notes></karakeep-notes>")
    }

    /// A page that changes all the time is read at a steady pace, not on every change.
    @Test func busyPagesAreReadAtASteadyPace() async throws {
        let page = try await MarkedPage("<p>Some words</p><p id=clock></p>")
        try await page.apply([mark("absent")])
        _ = try await page.page("setInterval(() => { clock.textContent = Math.random() }, 5)")
        try await Task.sleep(for: .seconds(2))
        let passes = try #require(try await page.run("return karakeepMarks.passes()") as? Int)
        #expect((3...8).contains(passes), "\(passes)")
    }

    @Test func fourColoursAndNotes() async throws {
        let page = try await MarkedPage("<p>red green blue yellow</p>")
        try await page.apply([mark("red", id: "1", color: .red), mark("green", id: "2", color: .green, note: " \n"),
                              mark("blue", id: "3", color: .blue, note: "Why"), mark("yellow", id: "4")])
        #expect(try await page.marks() == ["blue-light: blue", "green-light: green", "red-light: red",
                                           "yellow-light: yellow"])
    }

    @Test(arguments: [
        ("color:#111;background:#fff", "light"), ("color:#eee;background:#111", "dark"),
        ("color:#777;background:#000", "dark"), ("color:#777;background:#fff", "light"),
        ("color:oklch(0.95 0 0);background:oklch(0.2 0 0)", "dark"), ("color:#fff", "dark"), ("", "light"),
    ]) func shadeFollowsThePagesText(style: String, shade: String) async throws {
        let page = try await MarkedPage("<div style='\(style)'><p>Some words</p></div>")
        try await page.apply([mark("Some words")])
        #expect(try await page.marks() == ["yellow-\(shade): Some words"])
    }

    @Test func pageTurningDarkRepaints() async throws {
        let page = try await MarkedPage("<style>.dark body{background:#111;color:#eee}</style><p>Some words</p>")
        try await page.apply([mark("Some words")])
        _ = try await page.page("document.documentElement.className = 'dark'")
        try await Task.sleep(for: .milliseconds(700))
        #expect(try await page.marks() == ["yellow-dark: Some words"])
    }

    /// What is around a quote says more than its offset, which is from another copy of the text.
    @Test func surroundingsChooseBetweenRepeats() async throws {
        let page = try await MarkedPage("<p id=a>First, same words again.</p><p id=b>Second, same words apart.</p>")
        try await page.apply([mark("same words", at: 0, prefix: "Second, ", suffix: " apart.")])
        #expect(try await markedID(page) == ["b"])
        try await page.apply([mark("same words", at: 500, prefix: "First, ")])
        #expect(try await markedID(page) == ["a"])
    }

    @Test func pendingMarksHaveDashesAndNoColour() async throws {
        let page = try await MarkedPage("<p>Some words</p>")
        let item = PageMarks.Item(HighlightKeeper.Mark(
            quote: Quote(startOffset: 0, endOffset: 10, text: "Some words", prefix: nil, suffix: nil), color: .red), at: 0)
        _ = try await page.web.callAsyncJavaScript(
            PageMarks.applyBody, arguments: PageMarks.arguments(token: 1, items: [item], open: nil), contentWorld: PageMarks.world)
        #expect(try await page.marks() == ["pending-light: Some words"])
    }

    private func take(_ page: MarkedPage, selecting script: String) async throws -> (quote: Quote, at: Int)? {
        _ = try await page.page(script)
        return PageMarks.taken(try await page.run(PageMarks.takeBody))
    }

    @Test func theSelectionIsTakenAsAQuote() async throws {
        let page = try await MarkedPage("""
            <nav>Menu </nav><article><p id=a>One <b>two</b> three.</p><p style='display:none'>unseen</p><p id=b>Four five.</p></article>
            """)
        let (quote, at) = try #require(try await take(page, selecting:
            "getSelection().setBaseAndExtent(a.childNodes[1].firstChild, 0, b.firstChild, 5)"))
        #expect(quote.text == "two three.Four")
        // Offsets count from the article, as Karakeep's own reader does.
        #expect(quote.startOffset == 4 && quote.endOffset == 18 && at == 9)
        #expect(quote.prefix == "Menu One " && quote.suffix == " five.")
        // And it is dropped.
        #expect(try await page.page("return getSelection().isCollapsed") as? Bool == true)
        #expect(try await take(page, selecting: "") == nil)
    }

    @Test(arguments: ["getSelection().selectAllChildren(blank)", "getSelection().selectAllChildren(edit)", "field.select()"])
    func nothingToHighlight(script: String) async throws {
        let page = try await MarkedPage(
            "<p id=blank> &nbsp; </p><div id=edit contenteditable>Typed</div><input id=field value=Typed><p>Words</p>")
        #expect(try await take(page, selecting: script) == nil)
    }

    @Test func noteIsFoundUnderThePointer() async throws {
        let page = try await MarkedPage("<p style='margin:0;font:20px/30px Courier'>Noted words and plain ones</p>")
        try await page.apply([mark("Noted words", note: "Why"), mark("plain", id: "p")])
        func noteAt(_ x: Int, _ y: Int) async throws -> String? {
            try await page.run("return karakeepMarks.markAt(\(x), \(y))") as? String
        }
        #expect(try await noteAt(30, 22) == "h")
        #expect(try await noteAt(170, 22) == nil)
        #expect(try await noteAt(30, 200) == nil)
    }

    @Test func pageCannotReachTheScript() async throws {
        let page = try await MarkedPage("<p>Some words</p>")
        try await page.apply([mark("Some words", note: "Private note")])
        #expect(try await page.page("return typeof karakeepMarks + typeof window.webkit?.messageHandlers?.karakeep") as? String
                == "undefinedundefined")
        let sent = "\(PageMarks.arguments(token: 1, items: [PageMarks.Item(mark("Some words", note: "Private note"))], open: nil))"
        #expect(!sent.contains("Private"))
    }

    @Test func worksUnderAStrictPolicyAndClears() async throws {
        let page = try await MarkedPage("<meta http-equiv=Content-Security-Policy content=\"default-src 'none'\"><p>Some words</p>")
        try await page.apply([mark("Some words")])
        #expect(try await page.marks().count == 1)
        #expect(try await page.run("return document.adoptedStyleSheets.length") as? Int == 1)
        _ = try await page.run(PageMarks.clearBody)
        #expect(try await page.marks().isEmpty)
    }

    @Test func malformedMessagesAreDropped() {
        typealias Message = PageMarks.Message
        let spot: [String: Any] = ["id": "h", "lines": [[1.0, 2.0, 3.0, 4.0]]]
        #expect(Message(["type": "layout", "token": 1, "spots": [spot]])
                == .layout(token: 1, spots: [.init(id: "h", lines: [CGRect(x: 1, y: 2, width: 3, height: 4)])]))
        #expect(Message(["type": "layout", "token": 1, "spots": [spot], "scroll": [5.0, 60.0]])
                == .layout(token: 1, spots: [.init(id: "h", lines: [CGRect(x: 1, y: 2, width: 3, height: 4)], scroll: CGPoint(x: 5, y: 60))]))
        #expect(Message(["type": "click", "token": 1, "id": NSNull()]) == .click(token: 1, id: nil))
        #expect(Message(["type": "selection"]) == .noSelection)
        #expect(Message(["type": "selection", "x": 1.0, "y": 2.0, "width": 0.0, "height": 0.0]) == .selection(nil))
        #expect(Message(["type": "ready"]) == .ready)
        for bad: Any in ["ready", ["type": "other"], ["type": "click", "id": "h"],
                         ["type": "selection", "x": Double.nan, "y": 0.0, "width": 1.0, "height": 1.0],
                         ["type": "selection", "x": 1.0, "y": 0.0, "width": -1.0, "height": 1.0],
                         ["type": "selection", "x": 1.0],
                         ["type": "layout", "token": 1, "spots": [["id": "h", "lines": [[1.0]]]]],
                         ["type": "layout", "token": 1, "spots": [["id": "h", "lines": []]]],
                         ["type": "layout", "spots": []]] as [Any] {
            #expect(Message(bad) == nil, "\(bad)")
        }
        let good: [String: Any] = ["text": "ab", "start": 0, "end": 2, "at": 5, "prefix": "", "suffix": ""]
        #expect(PageMarks.taken(good)?.at == 5)
        for (key, value): (String, Any) in [("text", " "), ("end", 3), ("at", -1), ("prefix", String(repeating: "x", count: 33))] {
            #expect(PageMarks.taken(good.merging([key: value]) { $1 }) == nil, "\(key)")
        }
    }
}
