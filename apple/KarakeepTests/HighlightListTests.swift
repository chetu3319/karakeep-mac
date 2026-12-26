import AppKit
import KarakeepKit
import PDFKit
import SwiftUI
import Testing
import WebKit
@testable import Karakeep

/// Chooses highlights in the list of all of them, in the real window with the sample library. It never comes to the front.
@MainActor @Suite(.serialized) struct HighlightListTests {
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua]) func choosingOneGoesToItsPlace(appearance: NSAppearance.Name) async throws {
        let library = Library(client: PreviewAPI(result: .success(User(id: "u", name: "U"))))
        let defaults = try #require(UserDefaults(suiteName: "karakeep.tests.highlights.\(UUID().uuidString)"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 560),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentViewController = NSHostingController(rootView: LibraryView(library: library)
            .environment(\.webSource, .sample).defaultAppStorage(defaults))
        window.setContentSize(NSSize(width: 1200, height: 560))
        window.orderBack(nil)
        defer { window.close() }
        library.selection = .highlights
        await library.load()
        try await Task.sleep(for: .milliseconds(500))
        try picture(window, "list")
        let table = try #require(all(NSTableView.self, in: window).first { $0.numberOfRows == library.allHighlights.items.count })

        // Near the end of a long page, from Details.
        try choose("h4", in: table, library)
        try await wait("web page") { all(WKWebView.self, in: window).first?.isLoading == false }
        let web = try #require(all(WKWebView.self, in: window).first)
        try await wait("web jump") { (try? await place(in: web)) != nil }
        let at = try #require(try await place(in: web))
        #expect(abs(at - 0.4) < 0.1, "A little above the middle, not \(at)")
        try await Task.sleep(for: .milliseconds(200))
        let shot = try await web.takeSnapshot(configuration: nil)
        Attachment.record(try #require(shot.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }?.representation(using: .png, properties: [:])),
                          named: "flash.png")
        #expect(defaults.string(forKey: DetailTab.storageKey) == DetailTab.web.rawValue)
        try picture(window, "web")
        try await Task.sleep(for: .milliseconds(1200))
        try picture(window, "web, after the flash")

        // On the second page of a PDF.
        try choose("h5", in: table, library)
        try await wait("pages") { all(MarkedPDFView.self, in: window).first?.document != nil }
        let pdf = try #require(all(MarkedPDFView.self, in: window).first)
        func line(_ id: String) -> CGRect? {
            for number in 0..<(pdf.document?.pageCount ?? 0) {
                guard let page = pdf.document?.page(at: number) else { continue }
                if let mark = page.annotations.lazy.compactMap({ $0 as? MarkAnnotation }).first(where: { $0.markID == id }) {
                    return pdf.convert(mark.line, from: page)
                }
            }
            return nil
        }
        try await wait("PDF jump") { line("h5").map { pdf.bounds.contains($0) } == true }
        try await Task.sleep(for: .milliseconds(1200))
        #expect(line("h5").map { pdf.bounds.contains($0) } == true)
        try picture(window, "pdf, after the flash")

        // One whose words are gone moves nothing; the strip below says it couldn't be placed.
        try choose("h3", in: table, library)
        try await Task.sleep(for: .milliseconds(400))
        #expect(library.jump == nil && line("h5").map { pdf.bounds.contains($0) } == true)

        // Another in the same file, without loading it again.
        try choose("h2", in: table, library)
        try await wait("first page") { line("h2").map { pdf.bounds.contains($0) } == true }
        #expect(all(MarkedPDFView.self, in: window).first === pdf && line("h5").map { pdf.bounds.contains($0) } == false)
        // Last, as this takes the view out of its window for a moment.
        Attachment.record(try #require(try await rendered(pdf).representation(using: .png, properties: [:])), named: "pdf flash.png")

        // Another list closes it.
        library.selection = .all
        #expect(library.selectedBookmark == nil && library.selectedHighlight == nil)
    }

    @Test func aPageWithoutItsWordsSaysSo() async throws {
        let highlight = Highlight(id: "gone", bookmarkId: "b1", startOffset: 0, endOffset: 5, text: "words that were taken out")
        let library = Library(client: PDFAPI(highlights: [highlight]))
        let link = WebLink(bookmarkID: "b1", url: URL(string: "https://example.test/page")!)
        let shelf = ReaderShelf()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: WebTab(link: link, library: library, shelf: shelf, isActive: true)
            .environment(\.webSource, .sample))
        window.orderBack(nil)
        defer { window.close() }
        library.selectedBookmarkID = "b1"
        await library.open(QuotedHighlight(highlight: highlight))
        try await wait("reader") { shelf.webReaders[link]?.sought != nil }
        #expect(shelf.webReaders[link]?.isSoughtMissing == false)
        try await wait("missing", seconds: 12) { shelf.webReaders[link]?.isSoughtMissing == true }
        try picture(window, "not found")
    }

    /// How far down the page's window the sample's late sentence is, if it is in it.
    private func place(in web: WKWebView) async throws -> Double? {
        let found = try await web.callAsyncJavaScript("""
            const p = [...document.querySelectorAll('p')].find((p) => p.textContent.startsWith('What is worth'))
            const box = p.getBoundingClientRect()
            return (box.y + box.height / 2) / innerHeight
            """, arguments: [:], contentWorld: .page) as? Double
        return found.flatMap { $0 > 0 && $0 < 1 ? $0 : nil }
    }

    private func choose(_ id: String, in table: NSTableView, _ library: Library) throws {
        let row = try #require(library.allHighlights.items.firstIndex { $0.id == id })
        table.selectRowIndexes([row], byExtendingSelection: false)
    }

    private func all<V: NSView>(_ kind: V.Type, in window: NSWindow) -> [V] {
        func find(_ view: NSView) -> [V] { [view as? V].compactMap(\.self) + view.subviews.flatMap(find) }
        return window.contentView.map(find) ?? []
    }

    private func picture(_ window: NSWindow, _ name: String) throws {
        let view = try #require(window.contentView?.superview)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        Attachment.record(try #require(image.representation(using: .png, properties: [:])), named: "\(name).png")
    }

    private func wait(_ what: String, seconds: Double = 6, _ condition: () async -> Bool) async throws {
        for _ in 0..<Int(seconds * 20) {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        Issue.record("Timed out waiting for \(what)")
    }
}
