import AppKit
import KarakeepKit
import PDFKit
import SwiftUI
import Testing
@testable import Karakeep

@MainActor @Suite struct GeminiKeyTests {
    private let store = InMemoryCredentialStore()
    private func account(_ check: @escaping @Sendable (String) async -> ExplainError?) -> GeminiKey { GeminiKey(store: store, check: check) }

    @Test func aGoodKeyIsCheckedOnceAndKept() async throws {
        let key = account { $0 == "good" ? nil : .keyRefused }
        #expect(!key.isSaved && key.value == nil)
        await key.save("  good\n")
        #expect(key.isSaved && key.problem == nil && key.value == "good")
        // Another start of the app.
        #expect(account { _ in .failed }.isSaved)
        key.remove()
        #expect(!key.isSaved && key.value == nil)
        #expect(!account { _ in nil }.isSaved)
    }

    @Test func aRefusedKeyIsNotKept() async {
        let key = account { _ in .keyRefused }
        await key.save("bad")
        #expect(!key.isSaved && key.problem == "Gemini didn't accept your key." && key.value == nil)
        await key.save("  ")
        #expect(!key.isSaved)
    }

    @Test func notReachedIsSaidAndTheOldKeyStays() async throws {
        await account { _ in nil }.save("old")
        let key = account { _ in .offline }
        await key.save("new")
        #expect(key.value == "old" && key.isSaved)
        #expect(key.problem == "Can't reach Gemini. Check your connection.")
    }

    @Test func aLimitReachedStillMeansTheKeyIsGood() async {
        let key = account { _ in .limitReached }
        await key.save("good")
        #expect(key.isSaved && key.problem == nil)
    }
}

@MainActor @Suite struct CardPlacingTests {
    private func place(_ first: CGRect, _ last: CGRect? = nil, height: CGFloat = 200, pane: CGSize = CGSize(width: 800, height: 900))
        -> CardPlace { CardPlace(first: first, last: last ?? first, height: height, pane: pane, topInset: 50) }

    @Test func underTheWordsWhereThereIsRoom() {
        let line = CGRect(x: 300, y: 300, width: 200, height: 20)
        #expect(place(line).side == .below)
        #expect(place(line).origin(side: .below, width: 340) == CGPoint(x: 330, y: 328))
    }

    @Test func overThemWhereThereIsMore() {
        let line = CGRect(x: 300, y: 700, width: 200, height: 20)
        #expect(place(line).side == .above)
        #expect(place(line).origin(side: .above, width: 340).y == 492)
    }

    @Test func roomIsKeptForAnAnswerStillToCome() {
        // "Reading the passage…" would fit here, but not what follows it.
        #expect(place(CGRect(x: 300, y: 750, width: 200, height: 20), height: 60).side == .above)
    }

    @Test func itStaysOnItsSideUnlessItNoLongerFits() {
        let line = CGRect(x: 300, y: 555, width: 26, height: 23)
        #expect(place(line, height: 100).side(from: .below) == .below)
        #expect(place(line, height: 443).side(from: .below) == .above)
        #expect(place(line, height: 517).side(from: .above) == .pinned)
        // Over its words only for as long as it must be.
        #expect(place(line, height: 443).side(from: .pinned) == .above)
    }

    @Test func neverOffTheSides() {
        #expect(place(CGRect(x: 0, y: 300, width: 40, height: 20)).origin(side: .below, width: 340).x == 8)
        #expect(place(CGRect(x: 760, y: 300, width: 40, height: 20)).origin(side: .below, width: 340).x == 452)
    }

    @Test func overAPassageAsTallAsThePaneItStaysInSight() {
        let tall = place(CGRect(x: 100, y: 60, width: 600, height: 20), CGRect(x: 100, y: 880, width: 600, height: 20))
        #expect(tall.side == .pinned)
        #expect(tall.origin(side: .pinned, width: 340).y == 692)
        let gone = place(CGRect(x: 100, y: -900, width: 600, height: 20), CGRect(x: 100, y: -100, width: 600, height: 20))
        #expect(gone.origin(side: .pinned, width: 340).y < 0)
    }
}

@MainActor @Suite(.serialized) struct ExplainCardTests {
    private let model = StandInExplainer()
    private let pages = [PreviewPDF.pages[0], PreviewPDF.pages[1]]

    private struct Shown {
        let reader: PDFReader
        let host: NSView
        let window: NSWindow
        let view: MarkedPDFView
    }

    private func shown() async throws -> Shown {
        let reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"),
                               library: Library(client: PDFAPI(PreviewPDF.data(pages))), explaining: model)
        reader.load()
        try await wait("load") { reader.phase == .ready && reader.text != nil }
        let host = NSHostingView(rootView: PDFReaderView(reader: reader))
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        window.layoutIfNeeded()
        func find(_ view: NSView) -> MarkedPDFView? { view as? MarkedPDFView ?? view.subviews.lazy.compactMap(find).first }
        try await wait("view") { find(host)?.document != nil }
        return Shown(reader: reader, host: host, window: window, view: try #require(find(host)))
    }

    private func explain(_ words: String, in shown: Shown) async throws {
        let page = try #require(shown.view.document?.page(at: 0))
        let range = (try #require(page.string) as NSString).range(of: words)
        try #require(range.location != NSNotFound)
        shown.view.setCurrentSelection(page.selection(for: range), animate: false)
        try await wait("toolbar") { shown.reader.selectionBox != nil }
        shown.reader.explainSelection()
        try await wait("card") { shown.reader.explainer.phase != .writing && shown.reader.explainer.card.height > 0 }
    }

    private func tints(_ shown: Shown) -> [CardWords] {
        (0..<2).flatMap { shown.view.document?.page(at: $0)?.annotations ?? [] }.compactMap { $0 as? CardWords }
    }

    @Test func theCardStaysByTheTintedWordsAsTheyScroll() async throws {
        let shown = try await shown()
        defer { shown.window.close() }
        try await explain("Paper is made of fibres", in: shown)
        let explainer = shown.reader.explainer
        #expect(shown.view.currentSelection == nil && shown.reader.selectionBox == nil)
        #expect(tints(shown).count == 1 && explainer.lines.count == 1)
        // Only drawn: nothing to save, and nothing to click.
        #expect(shown.reader.marks.isEmpty)
        let words = try #require(explainer.lines.first), card = explainer.card
        #expect(abs(card.minY - words.maxY - 8) < 1.5 && card.width == 340)
        let clip = try #require(shown.view.documentView?.enclosingScrollView?.contentView)
        clip.scroll(to: CGPoint(x: clip.bounds.minX, y: clip.bounds.minY + (clip.isFlipped ? 30 : -30)))
        try await wait("moved") {
            let now = explainer.lines.first ?? words
            return now.minY < words.minY - 20 && abs(explainer.card.minY - now.maxY - 8) < 1.5
        }
        // It doesn't close by itself.
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(20))
            try #require(explainer.isOpen)
        }
        explainer.close()
        try await wait("gone") { tints(shown).isEmpty && explainer.lines.isEmpty }
    }

    @Test func aPressOnTheCardIsNotAPressElsewhere() async throws {
        let shown = try await shown()
        defer { shown.window.close() }
        try await explain("Paper is made of fibres", in: shown)
        let explainer = shown.reader.explainer
        func press(_ point: CGPoint) throws {
            let inWindow = shown.view.convert(CGPoint(x: point.x, y: shown.view.bounds.height - point.y), to: nil)
            shown.view.pressed(try #require(NSEvent.mouseEvent(
                with: .leftMouseDown, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: shown.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try press(CGPoint(x: explainer.card.midX, y: explainer.card.midY))
        #expect(explainer.isOpen)
        shown.view.click(at: CGPoint(x: 5, y: 5))
        #expect(!explainer.isOpen)
    }

    @Test func escapeClosesIt() async throws {
        let shown = try await shown()
        defer { shown.window.close() }
        try await explain("Paper is made of fibres", in: shown)
        let escape = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: shown.window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53))
        #expect(shown.window.performKeyEquivalent(with: escape))
        #expect(!shown.reader.explainer.isOpen)
    }

    @Test func theSourceIsShownOnItsPageAndTheCardCloses() async throws {
        let shown = try await shown()
        defer { shown.window.close() }
        model.reply { _ in .success(Explanation(text: "Yes.", quote: "why a poster ripples on a wet day.")) }
        try await explain("Paper is made of fibres", in: shown)
        guard case .ready(_, let source?) = shown.reader.explainer.phase else { Issue.record("no source"); return }
        let clip = try #require(shown.view.documentView?.enclosingScrollView?.contentView)
        let before = clip.bounds.minY
        shown.reader.show(source)
        #expect(!shown.reader.explainer.isOpen)
        try await wait("shown") { abs(clip.bounds.minY - before) > 50 }
        let page = try #require(shown.view.document?.page(at: 1))
        let (_, line) = try #require(shown.view.lines(of: source.spans).first)
        #expect(shown.view.bounds.intersects(shown.view.convert(line, from: page)))
    }

    @Test func theMenuOffersItOnlyInAPDF() async throws {
        let shown = try await shown()
        defer { shown.window.close() }
        let page = try #require(shown.view.document?.page(at: 0))
        shown.view.setCurrentSelection(page.selection(for: NSRange(location: 0, length: 7)), animate: false)
        let menu = NSMenu()
        shown.view.addHighlightItems(to: menu)
        #expect(menu.items.prefix(3).map(\.title) == ["Highlight", "Add Note", "Explain"])
        #expect(menu.items[3].isSeparatorItem)
        let web = NSMenu()
        HighlightMenu(highlight: { _, _ in }).add(to: web)
        #expect(web.items.map(\.title) == ["Highlight", "Add Note", ""])
        shown.reader.selection = shown.view.selectedSpans
        #expect(HighlightActions(shown.reader).canExplain)
        #expect(!HighlightActions(HighlightKeeper(bookmarkID: "b", library: shown.reader.library)).canExplain)
        menu.performActionForItem(at: 2)
        #expect(shown.reader.explainer.isOpen)
    }

    @Test func eachFailureSaysWhatToDo() {
        #expect(ExplainError.noKey.message == "Add your Gemini key to use Explain." && ExplainError.noKey.remedy == .key("Add key"))
        #expect(ExplainError.keyRefused.message == "Gemini didn't accept your key." && ExplainError.keyRefused.remedy == .key("Change key"))
        #expect(ExplainError.limitReached.message == "Gemini's limit is reached. Try again later." && ExplainError.limitReached.remedy == .retry)
        #expect(ExplainError.offline.message == "Can't reach Gemini. Check your connection." && ExplainError.offline.remedy == .retry)
        #expect(ExplainError.tooLong.message == "Select a shorter passage to explain." && ExplainError.tooLong.remedy == nil)
        #expect(ExplainError.declined.message == "Gemini wouldn't explain this passage." && ExplainError.declined.remedy == nil)
        #expect(ExplainError.failed.message == "Couldn't explain this." && ExplainError.failed.remedy == .retry)
    }
}
