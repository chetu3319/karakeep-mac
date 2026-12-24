import AppKit
import KarakeepKit
import PDFKit
import SwiftUI
import Testing
@testable import Karakeep

/// Behaves as the key window even where macOS won't bring a test host to the front.
private final class FrontWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }

    /// In an app that isn't active the first press would only activate it.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, let target = contentView?.superview?.hitTest(event.locationInWindow) {
            target.mouseDown(with: event)
        } else {
            super.sendEvent(event)
        }
    }
}

/// The whole library window, on screen behind the others, worked with the mouse through the app's own event queue. It
/// stands in as the key window without taking the keyboard from anyone, and only runs when asked:
///
///     TEST_RUNNER_PDF_WINDOW=1 xcodebuild test … -only-testing:KarakeepTests/PDFWindowTests
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PDF_WINDOW"] != nil))
struct PDFWindowTests {
    @Test func selectingNotingAndMovingBetweenMarks() async throws {
        func stored(_ text: String, _ id: String, note: String? = nil) -> Highlight {
            Highlight(id: id, bookmarkId: "b3", startOffset: 0, endOffset: 0, text: text, note: note)
        }
        let api = PDFAPI(highlights: [stored("Paper is made", "top", note: "first"),
                                      stored("Tear a strip each way", "a", note: "one"),
                                      stored("Office paper is near 80 gsm", "b")])
        let library = Library(client: api)
        await library.load()
        library.selectedBookmarkID = "b3"
        let defaults = try #require(UserDefaults(suiteName: "karakeep.tests.window.\(UUID().uuidString)"))
        defaults.set(DetailTab.web.rawValue, forKey: DetailTab.storageKey)

        let window = FrontWindow(contentRect: NSRect(x: 80, y: 80, width: 1400, height: 800),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: LibraryView(library: library).defaultAppStorage(defaults))
        host.sizingOptions = []
        host.sceneBridgingOptions = .all
        window.contentViewController = host
        window.setContentSize(NSSize(width: 1400, height: 800))
        defer { window.close() }
        window.orderBack(nil)

        func find(_ view: NSView) -> MarkedPDFView? { view as? MarkedPDFView ?? view.subviews.lazy.compactMap(find).first }
        try await wait("pages") { window.contentView.flatMap(find)?.document != nil }
        let view = try #require(window.contentView.flatMap(find))
        let page = try #require(view.document?.page(at: 0))
        try await wait("marks") { page.annotations.contains { $0 is MarkAnnotation } }

        func box(_ words: String) throws -> CGRect {
            let range = (try #require(page.string) as NSString).range(of: words)
            return view.convert(view.convert(try #require(page.selection(for: range)).bounds(for: page), from: page), to: nil)
        }
        func event(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: type == .leftMouseUp ? 0 : 1))
        }
        /// Through the app, as real ones go. The rest wait in the queue, as PDFKit follows the press in a loop of its own.
        func press(_ points: [CGPoint]) throws {
            let first = try #require(points.first), last = try #require(points.last)
            let down = try event(.leftMouseDown, first)
            for point in points.dropFirst() { NSApp.postEvent(try event(.leftMouseDragged, point), atStart: false) }
            NSApp.postEvent(try event(.leftMouseUp, last), atStart: false)
            NSApp.sendEvent(down)
        }
        func click(_ words: String) async throws {
            let box = try box(words)
            try press([CGPoint(x: box.midX, y: box.midY)])
            try await Task.sleep(for: .milliseconds(50))
        }
        func editor() -> NSTextView? {
            func find(_ view: NSView) -> NSTextView? { view as? NSTextView ?? view.subviews.lazy.compactMap(find).first }
            return find(view.notes)
        }
        /// The card or marker itself, as the mouse finds it.
        func clickNote(_ id: String) async throws {
            let note = try #require(view.notes.arranged.first { $0.key.id == id }, "no note for \(id)")
            try press([note.convert(CGPoint(x: note.bounds.midX, y: note.bounds.midY), to: nil)])
            try await Task.sleep(for: .milliseconds(50))
        }
        /// Time to take a picture of the window from outside.
        func pause(_ name: String) async throws {
            print("PDFWINDOW \(name) \(window.windowNumber)")
            fflush(stdout)
            try await Task.sleep(for: .seconds(1))
        }

        // The first line is below the toolbar, not under it.
        let top = try box("A field guide")
        #expect(top.maxY < window.contentLayoutRect.maxY, "\(top) \(window.contentLayoutRect)")
        try await pause("open")

        // Drag over some words: they are selected, and nothing is written yet.
        try await wait("notes") { view.notes.arranged.count == 2 }
        let words = try box("fibres that lie in a mat")
        try press([words.minX + 1, words.midX, words.maxX - 1].map { CGPoint(x: $0, y: words.midY) })
        try await wait("selected") { view.currentSelection?.string?.contains("that lie in a") == true }
        #expect(editor() == nil && api.writes.isEmpty)
        try await pause("selected")

        // A click elsewhere drops the selection; a click on a mark opens its note.
        try await click("Weight is")
        try await wait("dropped") { view.currentSelection?.string?.isEmpty != false }
        try await click("strip each")
        try await wait("first note") { editor()?.string == "one" }
        try await pause("note")

        // Typing, then straight to another mark: the text is saved and the other note opens and stays.
        editor()?.insertText(" more", replacementRange: NSRange(location: 3, length: 0))
        try await click("Office paper")
        try await wait("saved") { api.writes == [.update("a", HighlightChange(note: "one more"))] }
        try await Task.sleep(for: .seconds(1))
        let second = editor()?.string
        #expect(second == "", "the second note is open: \(second ?? "none")")
        try await pause("second")

        // Clicking away on the page saves what was typed.
        editor()?.insertText("two", replacementRange: NSRange(location: 0, length: 0))
        try await click("Weight is")
        try await wait("saved too") { api.writes.last == .update("b", HighlightChange(note: "two")) }
        try await wait("closed") { editor() == nil }

        // From one note to another by the cards themselves.
        try await clickNote("top")
        try await wait("card") { editor()?.string == "first" }
        editor()?.insertText("!", replacementRange: NSRange(location: 5, length: 0))
        try await clickNote("a")
        try await wait("card saved") { api.writes.last == .update("top", HighlightChange(note: "first!")) }
        try await wait("other card") { editor()?.string == "one more" }

        // And away from the pages altogether.
        editor()?.insertText("?", replacementRange: NSRange(location: 8, length: 0))
        try press([CGPoint(x: 60, y: 40)])
        try await wait("saved from outside") { api.writes.last == .update("a", HighlightChange(note: "one more?")) }
        try await wait("closed again") { editor() == nil }
        try await pause("done")
    }
}
