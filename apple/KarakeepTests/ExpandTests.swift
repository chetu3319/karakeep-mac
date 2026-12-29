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
        let before = edges(panes)
        let button = place(of: "Expand", in: window)
        #expect(button != nil)

        try press("Expand", in: window)
        try await wait("expanded") { closed(panes) == [true, true, false] }
        // Where the pointer already is.
        try await wait("the way back") { place(of: "Show bookmarks", in: window) == button }

        try press("Show bookmarks", in: window)
        try await wait("back, as wide as they were") { closed(panes) == [false, false, false] && edges(panes) == before }
    }

    /// Over the list alone there is no room for the toolbar's buttons: + would lie over the page.
    @Test func onlyExpandingClosesTheSidebar() async throws {
        let window = try await libraryWindow()
        defer { window.close() }
        let panes = try panes(of: window)
        func isFixed() -> Bool {
            panes.splitViewItems[0].canCollapse == false && window.toolbar?.items.contains { $0.itemIdentifier.rawValue.contains("toggleSidebar") } == false
        }
        #expect(isFixed())
        panes.splitView.setPosition(10, ofDividerAt: 0)
        try await Task.sleep(for: .milliseconds(300))
        #expect(closed(panes) == [false, false, false])
        // As a window from before could be left.
        panes.splitViewItems[0].isCollapsed = true
        try await wait("open again") { closed(panes) == [false, false, false] }

        try press("Expand", in: window)
        try await wait("expanded") { closed(panes) == [true, true, false] }
        try await wait("the way back") { labels(window).contains("Show bookmarks") }
        try press("Show bookmarks", in: window)
        try await wait("back") { closed(panes) == [false, false, false] }
        #expect(isFixed())
    }

    @Test func searchingBringsTheListBack() async throws {
        let window = try await libraryWindow()
        defer { window.close() }
        let panes = try panes(of: window)
        try press("Expand", in: window)
        try await wait("expanded") { closed(panes) == [true, true, false] }

        let search = try #require(window.toolbar?.items.lazy.compactMap { $0 as? NSSearchToolbarItem }.first)
        search.beginSearchInteraction()
        try await wait("back") { closed(panes) == [false, false, false] }
    }

    /// As large as the app's own at first.
    private func libraryWindow() async throws -> NSWindow {
        let library = Library(client: PDFAPI(highlights: []))
        await library.load()
        library.selectedBookmarkID = "b3"
        let defaults = try #require(UserDefaults(suiteName: "karakeep.tests.expand.\(UUID().uuidString)"))
        defaults.set(DetailTab.web.rawValue, forKey: DetailTab.storageKey)
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 960, height: 660),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: LibraryView(library: library).defaultAppStorage(defaults))
        host.sizingOptions = []
        host.sceneBridgingOptions = .all
        window.contentViewController = host
        window.setContentSize(NSSize(width: 960, height: 660))
        window.orderBack(nil)
        func pages(_ view: NSView) -> MarkedPDFView? { view as? MarkedPDFView ?? view.subviews.lazy.compactMap(pages).first }
        try await wait("pages") { window.contentView.flatMap(pages)?.document != nil }
        // The toolbar shows a button a moment before it takes a press.
        try await Task.sleep(for: .milliseconds(500))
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

    /// Where the sidebar and the list end.
    private func edges(_ panes: NSSplitViewController) -> [CGFloat] { panes.splitView.arrangedSubviews.prefix(2).map(\.frame.maxX) }

    /// Where a toolbar button starts.
    private func place(of label: String, in window: NSWindow) -> CGFloat? {
        window.toolbar?.visibleItems?.first { $0.label == label }?.view.map { $0.convert($0.bounds, to: nil).minX }
    }

    private func labels(_ window: NSWindow) -> [String] { window.toolbar?.visibleItems?.map(\.label) ?? [] }

    /// What the toolbar's overflow menu would run. A window behind the others gets no clicks in its toolbar.
    private func press(_ label: String, in window: NSWindow) throws {
        let item = try #require(window.toolbar?.visibleItems?.first { $0.label == label }, "no button \(label)")
        let menu = try #require(item.menuFormRepresentation)
        #expect(NSApp.sendAction(try #require(menu.action), to: menu.target, from: menu))
    }
}
