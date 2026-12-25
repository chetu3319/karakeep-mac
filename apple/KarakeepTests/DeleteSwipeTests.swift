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

/// The list of made-up bookmarks, in a window that never comes to the front. A swipe can't be made here, so these ask the
/// table for what a swipe to the left would show, and press it.
@MainActor @Suite struct DeleteSwipeTests {
    @Test func deleteIsBehindTheTrailingEdgeAndDeletesItsRow() async throws {
        let library = PreviewSession.makeLibrary()
        let window = try await show(library)
        defer { window.close() }
        let ids = library.bookmarks.map(\.id)
        let table = try #require(window.contentView.flatMap(table(in:)))
        #expect(table.numberOfRows == ids.count)
        #expect(table.delegate?.tableView?(table, rowActionsForRow: 1, edge: .leading).isEmpty != false)

        try press(table, row: 1)
        try await wait { library.bookmarks.count == ids.count - 1 && table.numberOfRows == ids.count - 1 }
        #expect(library.bookmarks.map(\.id) == ids.filter { $0 != ids[1] })
        #expect(window.attachedSheet == nil)
    }

    @Test func aRefusedDeleteKeepsTheRowAndSaysSo() async throws {
        let library = Library(client: Refusing())
        let window = try await show(library)
        defer { window.close() }
        let ids = library.bookmarks.map(\.id)
        let table = try #require(window.contentView.flatMap(table(in:)))

        try press(table, row: 0)
        try await wait { window.attachedSheet != nil }
        #expect(library.bookmarks.map(\.id) == ids)
        library.deleteFailure = nil
        try await wait { window.attachedSheet == nil }
    }

    private func show(_ library: Library) async throws -> NSWindow {
        await library.load()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 500),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: BookmarkListView(library: library))
        window.orderBack(nil)
        try await Task.sleep(for: .milliseconds(300))
        return window
    }

    private func press(_ table: NSTableView, row: Int) throws {
        let actions = try #require(table.delegate?.tableView?(table, rowActionsForRow: row, edge: .trailing))
        let action = try #require(actions.first)
        #expect(actions.count == 1 && action.style == .destructive)
        typealias Handler = @convention(block) (NSTableViewRowAction, Int) -> Void
        let handler = try #require(action.value(forKey: "handler"))
        unsafeBitCast(handler as AnyObject, to: Handler.self)(action, row)
    }

    private func table(in view: NSView) -> NSTableView? {
        (view as? NSTableView) ?? view.subviews.lazy.compactMap { table(in: $0) }.first
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        #expect(condition())
    }
}
