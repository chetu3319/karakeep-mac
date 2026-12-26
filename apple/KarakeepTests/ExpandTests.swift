import AppKit
import KarakeepKit
import SwiftUI
import Testing
@testable import Karakeep

/// The expand button in the whole library window.
@MainActor @Suite(.serialized)
struct ExpandTests {
    @Test func expandsThePageAndBringsTheBookmarksBack() async throws {
        let window = try await libraryWindow()
        defer { window.close() }
        let panes = try panes(of: window)
        #expect(closed(panes) == [false, false, false])

        try press("Expand", in: window)
        try await wait("expanded") { closed(panes) == [true, true, false] }
        try await wait("the way back") { labels(window).contains("Show bookmarks") }

        try press("Show bookmarks", in: window)
        try await wait("back") { closed(panes) == [false, false, false] }
    }

    @Test func aClosedSidebarStaysClosed() async throws {
        let window = try await libraryWindow()
        defer { window.close() }
        let panes = try panes(of: window)
        panes.splitViewItems[0].isCollapsed = true

        try press("Expand", in: window)
        try await wait("expanded") { closed(panes) == [true, true, false] }
        try await wait("the way back") { labels(window).contains("Show bookmarks") }
        try press("Show bookmarks", in: window)
        try await wait("back") { closed(panes) == [true, false, false] }
    }

    @Test func theSystemsSidebarButtonEndsItToo() async throws {
        let window = try await libraryWindow()
        defer { window.close() }
        let panes = try panes(of: window)
        try press("Expand", in: window)
        try await wait("expanded") { closed(panes) == [true, true, false] }

        panes.toggleSidebar(nil)
        try await wait("back") { closed(panes) == [false, false, false] }
        try await wait("button") { labels(window).contains("Expand") }
    }

    private func libraryWindow() async throws -> NSWindow {
        let library = Library(client: PDFAPI(highlights: []))
        await library.load()
        library.selectedBookmarkID = "b3"
        let defaults = try #require(UserDefaults(suiteName: "karakeep.tests.expand.\(UUID().uuidString)"))
        defaults.set(DetailTab.web.rawValue, forKey: DetailTab.storageKey)
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 1200, height: 700),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: LibraryView(library: library).defaultAppStorage(defaults))
        host.sizingOptions = []
        host.sceneBridgingOptions = .all
        window.contentViewController = host
        window.setContentSize(NSSize(width: 1200, height: 700))
        window.orderBack(nil)
        try await wait("button") { labels(window).contains("Expand") }
        return window
    }

    private func panes(of window: NSWindow) throws -> NSSplitViewController {
        func find(_ view: NSView) -> NSSplitViewController? {
            (view as? NSSplitView)?.delegate as? NSSplitViewController ?? view.subviews.lazy.compactMap(find).first
        }
        return try #require(window.contentView.flatMap(find))
    }

    /// Sidebar, list, page.
    private func closed(_ panes: NSSplitViewController) -> [Bool] { panes.splitViewItems.map(\.isCollapsed) }

    private func labels(_ window: NSWindow) -> [String] { window.toolbar?.visibleItems?.map(\.label) ?? [] }

    /// What the toolbar's overflow menu would run. A window behind the others gets no clicks in its toolbar.
    private func press(_ label: String, in window: NSWindow) throws {
        let item = try #require(window.toolbar?.visibleItems?.first { $0.label == label }, "no button \(label)")
        let menu = try #require(item.menuFormRepresentation)
        #expect(NSApp.sendAction(try #require(menu.action), to: menu.target, from: menu))
    }
}
