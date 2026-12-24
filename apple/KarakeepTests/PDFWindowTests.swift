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

/// The whole library window, on screen and in front, worked with the mouse through the app's own event queue. It takes the
/// keyboard for a few seconds, so it only runs when asked:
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

        let window = FrontWindow(contentRect: NSRect(x: 80, y: 80, width: 1100, height: 760),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: LibraryView(library: library).defaultAppStorage(defaults))
        host.sizingOptions = []
        host.sceneBridgingOptions = .all
        window.contentViewController = host
        window.setContentSize(NSSize(width: 1100, height: 760))
        defer { window.close() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)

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
        func popover() -> NSWindow? { window.childWindows?.first { $0.isVisible && $0.className.contains("Popover") } }
        func editor() -> NSTextView? {
            func find(_ view: NSView) -> NSTextView? { view as? NSTextView ?? view.subviews.lazy.compactMap(find).first }
            return popover()?.contentView.flatMap(find)
        }
        /// Time to take a picture of the window from outside.
        func pause(_ name: String) async throws {
            print("PDFWINDOW \(name) \(window.windowNumber) key=\(window.isKeyWindow)")
            try await Task.sleep(for: .seconds(1))
        }

        // The first line is below the toolbar, not under it.
        let top = try box("A field guide")
        #expect(top.maxY < window.contentLayoutRect.maxY, "\(top) \(window.contentLayoutRect)")
        try await pause("open")

        // Drag over some words: they are selected, and nothing is written yet.
        let words = try box("fibres that lie in a mat")
        try press([words.minX + 1, words.midX, words.maxX - 1].map { CGPoint(x: $0, y: words.midY) })
        try await wait("selected") { view.currentSelection?.string?.contains("that lie in a") == true }
        #expect(popover() == nil && api.writes.isEmpty)
        try await pause("selected")

        // A click elsewhere drops the selection; a click on a mark opens it.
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
        #expect(second == "", "the second note is open: \(second ?? "no popover")")
        try await pause("second")

        // Clicking away saves what was typed.
        if popover() == nil { try await click("Office paper") }
        try await wait("second note") { editor() != nil }
        editor()?.insertText("two", replacementRange: NSRange(location: 0, length: 0))
        try await click("Weight is")
        try await wait("saved too") { api.writes.last == .update("b", HighlightChange(note: "two")) }
        try await wait("closed") { popover() == nil }
    }
}
