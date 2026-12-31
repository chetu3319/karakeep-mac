import AppKit
import KarakeepKit
import PDFKit
import SwiftUI
import Testing
@testable import Karakeep

@MainActor @Suite(.serialized) struct CitationCardTests {
    private let finder = StandInFinder()
    private let model = StandInExplainer()

    private struct Shown {
        let reader: PDFReader
        let window: NSWindow
        let view: MarkedPDFView

        /// The middle of that link of a page, in the view.
        @MainActor func link(_ number: Int, page: Int = 1) throws -> CGPoint {
            let page = try #require(view.document?.page(at: page))
            let links = page.annotations.filter { $0.type == "Link" }.sorted { ($1.bounds.midY, $0.bounds.minX) < ($0.bounds.midY, $1.bounds.minX) }
            try #require(links.count > number)
            let box = view.convert(links[number].bounds, from: page)
            return CGPoint(x: box.midX, y: box.midY)
        }

        @MainActor var clip: NSClipView { view.documentView!.enclosingScrollView!.contentView }
    }

    private func shown(highlights: [Highlight] = [], height: CGFloat = 700) async throws -> Shown {
        let reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"),
                               library: Library(client: PDFAPI(highlights: highlights)), explaining: model, finding: finder)
        reader.load()
        try await wait("load") { reader.phase == .ready && reader.text != nil && reader.marks.count == highlights.count }
        let host = NSHostingView(rootView: PDFReaderView(reader: reader))
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        window.layoutIfNeeded()
        func find(_ view: NSView) -> MarkedPDFView? { view as? MarkedPDFView ?? view.subviews.lazy.compactMap(find).first }
        try await wait("view") { find(host)?.document != nil }
        let shown = Shown(reader: reader, window: window, view: try #require(find(host)))
        // The page with the citations.
        shown.view.go(to: Destination(page: 1, x: nil, y: 640))
        try await wait("page") { shown.view.bounds.contains((try? shown.link(0)) ?? .zero) }
        return shown
    }

    private func event(_ type: NSEvent.EventType, _ point: CGPoint, in shown: Shown) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: shown.view.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: shown.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// As the mouse does: what follows is waiting when the press is told.
    private func press(at point: CGPoint, draggedTo end: CGPoint? = nil, in shown: Shown) throws {
        if let end {
            for part in [0.3, 0.6, 1] {
                let between = CGPoint(x: point.x + (end.x - point.x) * part, y: point.y + (end.y - point.y) * part)
                NSApp.postEvent(try event(.leftMouseDragged, between, in: shown), atStart: false)
            }
        }
        NSApp.postEvent(try event(.leftMouseUp, end ?? point, in: shown), atStart: false)
        shown.view.mouseDown(with: try event(.leftMouseDown, point, in: shown))
    }

    @Test func aClickOpensTheCardByTheCitationAndThePageStays() async throws {
        let shown = try await shown()
        defer { shown.window.close() }
        let before = shown.clip.bounds
        try press(at: try shown.link(1), in: shown)
        let lookup = shown.reader.lookup
        #expect(lookup.isOpen && lookup.citation?.reference.hasPrefix("[2] Ines Marlowe") == true)
        try await wait("card") { lookup.card.height > 100 }
        #expect(abs(shown.clip.bounds.minY - before.minY) < 0.01)
        let words = try #require(lookup.lines.first)
        #expect(lookup.lines.count == 1 && abs(lookup.card.minY - words.maxY - 8) < 1.5)
        let tints = shown.view.document?.page(at: 1)?.annotations.compactMap { $0 as? CardWords }
        #expect(tints?.count == 1)
        lookup.close()
        try await wait("unmarked") { shown.view.document?.page(at: 1)?.annotations.contains { $0 is CardWords } == false }
    }

    @Test func aDragFromACitationSelects() async throws {
        let shown = try await shown()
        defer { shown.window.close() }
        let from = try shown.link(1), before = shown.clip.bounds
        try press(at: from, draggedTo: CGPoint(x: from.x - 90, y: from.y), in: shown)
        #expect(!shown.reader.lookup.isOpen)
        try await wait("selected") { shown.view.currentSelection?.string?.contains("good [2") == true }
        #expect(shown.view.document?.page(at: 1)?.annotations.allSatisfy(\.shouldDisplay) == true)
        #expect(abs(shown.clip.bounds.minY - before.minY) < 0.01)
    }

    @Test func aCitationInAHighlightOpensTheCitation() async throws {
        let shown = try await shown(highlights: [
            Highlight(id: "h", bookmarkId: "b3", startOffset: 0, endOffset: 0, text: "along the grain first [1]", note: "Mine."),
        ])
        defer { shown.window.close() }
        try await wait("drawn") { shown.view.document?.page(at: 1)?.annotations.contains { $0 is MarkAnnotation } == true }
        try press(at: try shown.link(0), in: shown)
        #expect(shown.reader.lookup.isOpen && shown.reader.openID == nil)
    }

    @Test func escapeAndAClickElsewhereCloseIt() async throws {
        let shown = try await shown()
        defer { shown.window.close() }
        try press(at: try shown.link(0), in: shown)
        try await wait("card") { shown.reader.lookup.card.height > 0 }
        let escape = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: shown.window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53))
        #expect(shown.window.performKeyEquivalent(with: escape))
        #expect(!shown.reader.lookup.isOpen)
        try press(at: try shown.link(0), in: shown)
        #expect(shown.reader.lookup.isOpen)
        shown.view.click(at: CGPoint(x: 5, y: 5))
        #expect(!shown.reader.lookup.isOpen)
    }

    /// Its keys are never out of the pane, however long the summary is.
    @Test(arguments: [700, 560, 440]) func aLongCardFitsBesideTheCitationAndItsTextScrolls(paneHeight: CGFloat) async throws {
        let long = String(repeating: "A sentence that goes on about paper and its grain for quite some time. ", count: 14)
        finder.reply(.success(CitedPaper(title: "On folding", authors: ["Ada One"], year: 2001, summary: .abstract(long),
                                         address: URL(string: "https://e.com/p")!, semanticScholar: nil)))
        finder.hold()
        model.holdReasons()
        model.reply(reason: "Cited as the source of the claim that a sheet's grain is set while it is made.")
        let shown = try await shown(height: paneHeight)
        defer { shown.window.close() }
        // The citation in the middle, with as little room over it as under it.
        let link = try #require(shown.view.link(at: try shown.link(1)))
        shown.reader.show(Explainer.Source(page: 1, quote: "", spans: try #require(shown.reader.citation(of: link)).spans))
        try await Task.sleep(for: .milliseconds(100))
        try press(at: try shown.link(1), in: shown)
        let lookup = shown.reader.lookup
        try await wait("looking") { lookup.card.height > 60 }
        finder.release()
        try await wait("found") { lookup.saving == .notSaved }
        try await Task.sleep(for: .milliseconds(100))
        model.releaseReasons()
        try await wait("reason") { lookup.reason != nil }
        try await wait("settled") {
            let words = try #require(lookup.lines.first)
            let pane = CGRect(origin: .zero, size: shown.view.bounds.size)
            return lookup.scrolls && pane.contains(lookup.card) && !lookup.card.intersects(words)
        }
        lookup.close()
        #expect(!lookup.scrolls)
    }

    @Test func toTheReferencesAndBack() async throws {
        let shown = try await shown()
        defer { shown.window.close() }
        try press(at: try shown.link(1), in: shown)
        shown.reader.showInReferences()
        try await wait("references") { shown.view.currentPage?.label == "3" || shown.view.document.map { $0.index(for: shown.view.currentPage!) } == 2 }
        #expect(shown.reader.wayBack?.first?.page == 1)
        shown.reader.goBack()
        try await wait("back") { shown.view.bounds.contains(try shown.link(1)) }
        #expect(shown.reader.wayBack == nil)
    }

    /// What `-sampleLibrary` shows.
    @Test func theSampleHasAPaperThatIsSavedOneThatIsNotAndOneNotFound() async throws {
        let document = try #require(PDFDocument(data: PreviewPDF.data(PreviewPDF.pages)))
        let citations = PDFCitations(document)
        let links = try #require(document.page(at: 1)).annotations.filter { $0.type == "Link" }
            .sorted { ($1.bounds.midY, $0.bounds.minX) < ($0.bounds.midY, $1.bounds.minX) }
        let found = links.compactMap { citations.citation(for: $0)?.reference }
        try #require(found.count == 3)
        let library = Library(client: PreviewAPI(result: .success(PreviewSession.user)))
        #expect(found[2].hasPrefix("[3] Cy Harrow"))
        let first = try #require(try await SamplePaperFinder().paper(for: Reference(found[0])))
        let second = try #require(try await SamplePaperFinder().paper(for: Reference(found[1])))
        #expect(await library.savedID(of: first.address) == "b7")
        #expect(await library.savedID(of: second.address) == nil)
        #expect(try await SamplePaperFinder().paper(for: Reference(found[2])) == nil)
    }

    @Test func authorsPastThreeAreCounted() {
        func byline(_ authors: [String], _ year: Int?) -> String? {
            CitationCard.byline(CitedPaper(title: "T", authors: authors, year: year, summary: nil, address: URL(string: "https://e.com")!, semanticScholar: nil))
        }
        #expect(byline(["Ada One"], 2001) == "Ada One · 2001")
        #expect(byline(["A", "B", "C"], nil) == "A, B, and C")
        #expect(byline(["Ada One", "B", "C", "D", "E", "F"], 2017) == "Ada One and 5 others · 2017")
        #expect(byline([], nil) == nil)
    }
}
