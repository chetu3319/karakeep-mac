import AppKit
import KarakeepKit
import SwiftUI
import Testing
@testable import Karakeep

/// Types in the real window's search field. The window never comes to the front.
@MainActor @Suite(.serialized) struct SearchTests {
    @Test func typingSearchesAndClearingGoesBack() async throws {
        let library = Library(client: PreviewAPI(result: .success(User(id: "u", name: "U")), bookmarks: PreviewBookmarks.many(130)))
        await library.load()
        let defaults = try #require(UserDefaults(suiteName: "karakeep.tests"))
        defaults.removePersistentDomain(forName: "karakeep.tests")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 600),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: LibraryView(library: library)
            .environment(\.webSource, .sample).defaultAppStorage(defaults))
        window.setContentSize(NSSize(width: 960, height: 600))
        window.orderBack(nil)
        defer { window.close() }
        try await wait { field(window) != nil }
        let field = try #require(field(window))
        try picture(window, "before")

        try await type("fold", in: field)
        try await wait { library.listedQuery == "fold" }
        #expect(library.bookmarks.map(\.id) == ["b7", "b9"])
        library.selectedBookmarkID = "b7"
        try await Task.sleep(for: .milliseconds(400))
        try picture(window, "results")
        window.appearance = NSAppearance(named: .darkAqua)
        try await Task.sleep(for: .milliseconds(300))
        try picture(window, "results, dark")
        window.appearance = nil

        try await type("zzz", in: field)
        try await wait { library.listedQuery == "zzz" }
        try await Task.sleep(for: .milliseconds(300))
        try picture(window, "nothing found")

        try await type("", in: field)
        try await wait { library.listedQuery.isEmpty && library.phase == .loaded }
        #expect(library.bookmarks.count == 50 && library.selectedBookmark?.id == "b7")

        // Results come in pages too, and choosing a list empties the field.
        try await type("pamphlet", in: field)
        try await wait { library.listedQuery == "pamphlet" }
        #expect(library.bookmarks.count == 50 && library.hasMore)
        library.selection = .list("l1")
        try await wait { field.stringValue.isEmpty }
        #expect(library.query.isEmpty)
        try await Task.sleep(for: .milliseconds(500))
        #expect(library.query.isEmpty, "What was typed is not searched for again")
    }

    private func field(_ window: NSWindow) -> NSSearchField? {
        for item in window.toolbar?.items ?? [] {
            if let search = item as? NSSearchToolbarItem { return search.searchField }
            if let found = item.view.flatMap(find) { return found }
        }
        return window.contentView?.superview.flatMap(find)
    }

    private func find(_ view: NSView) -> NSSearchField? {
        (view as? NSSearchField) ?? view.subviews.lazy.compactMap { find($0) }.first
    }

    private func type(_ text: String, in field: NSSearchField) async throws {
        field.stringValue = text
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
        field.sendAction(field.action, to: field.target)
        try await Task.sleep(for: .milliseconds(100))
    }

    private func picture(_ window: NSWindow, _ name: String) throws {
        let view = try #require(window.contentView?.superview)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        Attachment.record(try #require(image.representation(using: .png, properties: [:])), named: "\(name).png")
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        #expect(condition())
    }
}
