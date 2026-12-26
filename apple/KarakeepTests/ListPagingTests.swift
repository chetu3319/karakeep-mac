import AppKit
import KarakeepKit
import SwiftUI
import Testing
@testable import Karakeep

/// Scrolls the list of made-up bookmarks to its end, in a window that never comes to the front.
@MainActor @Suite(.serialized) struct ListPagingTests {
    private let user = User(id: "u", name: "U")

    @Test func scrollingDownBringsEveryBookmark() async throws {
        let library = Library(client: PreviewAPI(result: .success(user), bookmarks: PreviewBookmarks.many(130)))
        let (window, table) = try await show(library)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(700))
        #expect(library.bookmarks.count == 50, "Nothing more is asked for at the top")

        // The list guesses the height of rows it has yet to show, so half way down can already count as near the end.
        scroll(table, to: 10)
        try await Task.sleep(for: .milliseconds(700))
        #expect(library.bookmarks.count == 50)

        // Rows arrive below, and nothing on screen moves. Not yet at the end, so no spinner is seen.
        scroll(table, to: 40)
        let place = table.visibleRect.minY
        try await wait { library.bookmarks.count == 100 }
        try await Task.sleep(for: .milliseconds(300))
        #expect(abs(table.visibleRect.minY - place) < 1)

        scroll(table, to: 100)
        try await wait { library.bookmarks.count == 130 }
        #expect(!library.hasMore)
        try await Task.sleep(for: .milliseconds(300))
        // The line about more to come has gone.
        #expect(table.numberOfRows == 130)

        // One far down can be chosen, and is still open after a reload brings back the first page only.
        table.selectRowIndexes([120], byExtendingSelection: false)
        try await wait { library.selectedBookmark?.id == "m120" }
        await library.load()
        try await Task.sleep(for: .milliseconds(500))
        #expect(library.selectedBookmark?.id == "m120")
    }

    /// Fifty rows don't fill a very tall window.
    @Test func aTallWindowIsFilled() async throws {
        let library = Library(client: PreviewAPI(result: .success(user), bookmarks: PreviewBookmarks.many(230)))
        let (window, _) = try await show(library, height: 5000)
        defer { window.close() }
        try await wait { library.bookmarks.count >= 150 }
    }

    @Test func aFailureShowsAKeyToTryAgain() async throws {
        let library = Library(client: PreviewAPI(result: .success(user), bookmarks: PreviewBookmarks.many(130),
                                                 moreError: .unreachable))
        let (window, table) = try await show(library)
        defer { window.close() }
        scroll(table, to: 50)
        try await wait { library.more == .failed(.unreachable) }
        try await Task.sleep(for: .milliseconds(300))
        scroll(table, to: 50)
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: name)
            try await Task.sleep(for: .milliseconds(200))
            try picture(window, "failed \(name.rawValue)")
        }
        // It does not go on asking by itself.
        #expect(library.more == .failed(.unreachable) && library.bookmarks.count == 50)
    }

    private func show(_ library: Library, height: CGFloat = 500) async throws -> (NSWindow, NSTableView) {
        await library.load()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: height),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: BookmarkListView(library: library).frame(width: 320, height: height))
        window.orderBack(nil)
        try await Task.sleep(for: .milliseconds(400))
        return (window, try #require(window.contentView.flatMap(table(in:))))
    }

    private func scroll(_ table: NSTableView, to row: Int) {
        table.scrollRowToVisible(min(row, table.numberOfRows - 1))
    }

    private func picture(_ window: NSWindow, _ name: String) throws {
        let view = try #require(window.contentView)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        Attachment.record(try #require(image.representation(using: .png, properties: [:])), named: "\(name).png")
    }

    private func table(in view: NSView) -> NSTableView? {
        (view as? NSTableView) ?? view.subviews.lazy.compactMap { table(in: $0) }.first
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        #expect(condition())
    }
}
