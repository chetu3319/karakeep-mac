import AppKit
import KarakeepKit
import SwiftUI
import Testing
@testable import Karakeep

/// Lists the made-up bookmarks and deletes none.
private struct Refusing: KarakeepAPI {
    let inner = PreviewAPI(result: .failure(.unreachable))
    func deleteBookmark(id: String) async throws(KarakeepError) { throw .unreachable }
    func me() async throws(KarakeepError) -> User { try await inner.me() }
    func stats() async throws(KarakeepError) -> UserStats { try await inner.stats() }
    func lists() async throws(KarakeepError) -> [BookmarkList] { try await inner.lists() }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { try await inner.tags() }
    func assetData(id: String) async throws(KarakeepError) -> Data { try await inner.assetData(id: id) }
    func pdfData(id: String) async throws(KarakeepError) -> Data { try await inner.pdfData(id: id) }
    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] { [] }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight { throw .unreachable }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight { throw .unreachable }
    func deleteHighlight(id: String) async throws(KarakeepError) { throw .unreachable }
    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: PreviewBookmarks.all, nextCursor: nil)
    }
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: PreviewBookmarks.all, nextCursor: nil)
    }
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: PreviewBookmarks.all, nextCursor: nil)
    }
}

/// Swipes the list of made-up bookmarks and presses the key, in a window that never comes to the front.
@MainActor @Suite(.serialized) struct DeleteSwipeTests {
    @Test func theRowFollowsAndStopsAtTheKey() {
        let swipe = RowSwipe()
        swipe.begin("a")
        swipe.move(by: 30)
        #expect(swipe.offset(of: "a") == 0)
        swipe.begin("a")
        swipe.move(by: -20)
        #expect(swipe.offset(of: "a") == -20 && swipe.offset(of: "b") == 0)
        swipe.move(by: -2000)
        #expect(swipe.offset > -RowSwipe.reveal - 16)
        swipe.end()
        #expect(swipe.offset == -RowSwipe.reveal)
        // Another row's swipe puts this one back.
        swipe.begin("b")
        swipe.move(by: -10)
        swipe.move(by: -1)
        #expect(swipe.offset(of: "a") == 0 && swipe.offset(of: "b") == -11)
        // Not half way, and slow.
        swipe.end()
        #expect(swipe.id == nil && swipe.offset == 0)
    }

    /// A finger's last step before lifting is often nothing, so its speed is given.
    @Test func aFlickIsJudgedByTheSpeedGiven() {
        let swipe = RowSwipe()
        for (distance, speed, opens) in [(-10, -8, true), (-40, 8, false), (-40, 0, true), (-10, 0, false)] as [(CGFloat, CGFloat, Bool)] {
            swipe.close()
            swipe.begin("a")
            swipe.move(by: distance)
            swipe.move(by: 0)
            swipe.end(speed: speed)
            #expect(swipe.offset == (opens ? -RowSwipe.reveal : 0), "\(distance) \(speed)")
        }
    }

    @Test func swipingShowsTheKeyAndPressingItDeletes() async throws {
        // None with a picture, as one arriving late would be a difference too.
        let library = PreviewSession.makeLibrary(bookmarks: PreviewBookmarks.many(20).filter { $0.thumbnail == nil })
        let window = try await show(library)
        defer { window.close() }
        let ids = library.bookmarks.map(\.id)
        let table = try #require(window.contentView.flatMap(table(in:)))
        let before = try picture(window, "closed")
        // More than was asked for, as the search field brings a toolbar.
        let height = try #require(window.contentView).bounds.height

        try await swipe(table, row: 1, by: -300)
        let open = try picture(window, "open")
        #expect(library.bookmarks.map(\.id) == ids)
        // Only the swiped row's own content has changed: not the lines above and below it, nor any other row.
        let row = table.convert(table.rect(ofRow: 1), to: nil)
        let changed = try #require(changedRows(before, open, height: height))
        #expect(changed.lowerBound > height - row.maxY + 2 && changed.upperBound < height - row.minY - 3, "\(changed) \(row)")

        try await swipe(table, row: 1, by: 300)
        let closed = try picture(window, "closed again")
        #expect(changedRows(before, closed, height: height) == nil)
        // Up and down is the list's own, and puts an open row back; so does a mouse's wheel.
        for wheel in [false, true] {
            try await swipe(table, row: 1, by: -300)
            try await scroll(table, row: 1, by: -4, wheel: wheel)
            #expect(table.visibleRect.minY > 0, "wheel \(wheel)")
            table.scroll(.zero)
            try await Task.sleep(for: .milliseconds(200))
            #expect(changedRows(before, try picture(window, "scrolled"), height: height) == nil)
        }

        // Where the key would be, a press does nothing until it is there.
        try await click(table, row: 1)
        #expect(library.bookmarks.map(\.id) == ids)
        try await swipe(table, row: 1, by: -300)
        try await click(table, row: 1)
        try await wait { library.bookmarks.count == ids.count - 1 }
        #expect(library.bookmarks.map(\.id) == ids.filter { $0 != ids[1] })
        try await Task.sleep(for: .milliseconds(500))
        _ = try picture(window, "deleted")
        #expect(window.attachedSheet == nil)
    }

    @Test func aRefusedDeleteKeepsTheRowAndSaysSo() async throws {
        let library = Library(client: Refusing())
        let window = try await show(library)
        defer { window.close() }
        let ids = library.bookmarks.map(\.id)
        let table = try #require(window.contentView.flatMap(table(in:)))
        library.selectedBookmarkID = ids[0]
        window.appearance = NSAppearance(named: .aqua)

        try await swipe(table, row: 0, by: -300)
        _ = try picture(window, "open, selected")
        try await click(table, row: 0)
        try await wait { window.attachedSheet != nil }
        #expect(library.bookmarks.map(\.id) == ids)
        // Closed as a person closes it. Clearing the failure from here has crashed AppKit while the sheet slid away.
        let sheet = try #require(window.attachedSheet)
        try #require(sheet.contentView.flatMap(button(in:))).performClick(nil)
        try await wait { window.attachedSheet == nil }
        #expect(library.actionFailure == nil)
    }

    private func show(_ library: Library) async throws -> NSWindow {
        await library.load()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 500),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: BookmarkListView(library: library).modifier(ActionFailures(library: library)))
        window.orderBack(nil)
        // On a busy Mac the rows can come late, and nothing can be swiped or compared before they are drawn.
        try await wait {
            guard let table = window.contentView.flatMap(table(in:)), table.numberOfRows > 1 else { return false }
            return table.rowView(atRow: 1, makeIfNecessary: false) != nil
        }
        try await Task.sleep(for: .milliseconds(400))
        return window
    }

    /// Two fingers moving over a row. Given to this app only, so nothing else on the Mac is scrolled.
    private func swipe(_ table: NSTableView, row: Int, by across: Int) async throws {
        let steps = 10
        try await send(table, row: row, [(1, 0, 0)] + Array(repeating: (2, across / steps, 0), count: steps) + [(4, 0, 0)])
    }

    /// The list moves by the first event of a made-up scroll only, as Apple's plain list does.
    private func scroll(_ table: NSTableView, row: Int, by down: Int, wheel: Bool) async throws {
        try await send(table, row: row, wheel ? [(0, 0, down)] : [(1, 0, down), (4, 0, 0)])
    }

    private func send(_ table: NSTableView, row: Int, _ steps: [(phase: Int64, across: Int, down: Int)]) async throws {
        let window = try #require(table.window)
        let rect = table.convert(table.rect(ofRow: row), to: nil)
        // Not public: without it the event is over no row.
        typealias SetWindowLocation = @convention(c) (CGEvent, CGPoint) -> Void
        let symbol = try #require(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation"))
        let setWindowLocation = unsafeBitCast(symbol, to: SetWindowLocation.self)
        for step in steps {
            let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                             wheel1: Int32(step.down), wheel2: Int32(-step.across), wheel3: 0))
            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: step.phase)
            // The number of the window it is for; the field has no name.
            event.setIntegerValueField(try #require(CGEventField(rawValue: 51)), value: Int64(window.windowNumber))
            setWindowLocation(event, CGPoint(x: rect.midX, y: window.frame.height - rect.midY))
            let made = try #require(NSEvent(cgEvent: event))
            #expect(made.window === window && rect.contains(made.locationInWindow))
            // An event made here is of the unnatural kind, whose distances are the other way round from the fingers'.
            #expect(!made.isDirectionInvertedFromDevice)
            NSApp.postEvent(made, atStart: false)
            try await Task.sleep(for: .milliseconds(16))
        }
        try await Task.sleep(for: .milliseconds(500))
    }

    private func click(_ table: NSTableView, row: Int) async throws {
        let window = try #require(table.window)
        let rect = table.convert(table.rect(ofRow: row), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: rect.maxX - 36, y: rect.midY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            NSApp.postEvent(event, atStart: false)
            try await Task.sleep(for: .milliseconds(60))
        }
        try await Task.sleep(for: .milliseconds(200))
    }

    private func picture(_ window: NSWindow, _ name: String) throws -> NSBitmapImageRep {
        let view = try #require(window.contentView)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        Attachment.record(try #require(image.representation(using: .png, properties: [:])), named: "\(name).png")
        return image
    }

    /// The heights, in points from the top, between which two pictures differ.
    private func changedRows(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, height: CGFloat) -> ClosedRange<CGFloat>? {
        let scale = CGFloat(a.pixelsHigh) / height
        let rows = (0..<a.pixelsHigh).filter { y in
            stride(from: 0, to: a.pixelsWide - 20, by: 1).contains { a.colorAt(x: $0, y: y) != b.colorAt(x: $0, y: y) }
        }
        guard let first = rows.first, let last = rows.last else { return nil }
        return CGFloat(first) / scale...CGFloat(last) / scale
    }

    private func button(in view: NSView) -> NSButton? {
        (view as? NSButton) ?? view.subviews.lazy.compactMap { button(in: $0) }.first
    }

    private func table(in view: NSView) -> NSTableView? {
        (view as? NSTableView) ?? view.subviews.lazy.compactMap { table(in: $0) }.first
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        #expect(condition())
    }
}
