import AppKit
import SwiftUI
import Testing
import KarakeepKit
@testable import Karakeep

private final class RecordingAPI: KarakeepAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var _stats = 0, _pages = 0
    private var _listsAsked: [String] = []
    var listsAsked: [String] { lock.withLock { _listsAsked } }
    var statsCalls: Int { lock.withLock { _stats } }
    var pageCalls: Int { lock.withLock { _pages } }

    func assetData(id: String) async throws(KarakeepError) -> Data { Data() }
    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] { [] }
    func pdfData(id: String) async throws(KarakeepError) -> Data { throw .server(status: 404) }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight { throw .server(status: 404) }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        throw .server(status: 404)
    }
    func deleteHighlight(id: String) async throws(KarakeepError) {}
    func me() async throws(KarakeepError) -> User { User(id: "u", name: "T", email: nil) }
    func stats() async throws(KarakeepError) -> UserStats {
        lock.withLock { _stats += 1 }
        return UserStats(numBookmarks: 3, numFavorites: 0, numArchived: 0, numTags: 0, numLists: 0, numHighlights: 0)
    }
    func lists() async throws(KarakeepError) -> [BookmarkList] { [BookmarkList(id: "l1", name: "Reading")] }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { [] }
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        lock.withLock { _listsAsked.append(id) }
        return Page(items: [], nextCursor: nil)
    }
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: [], nextCursor: nil)
    }
    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        lock.withLock { _pages += 1 }
        return Page(items: PreviewBookmarks.all, nextCursor: nil)
    }
}

@MainActor @Suite struct SignedInLibraryTests {
    /// The signed-in view must actually appear and load once; it was once an empty Group that never did.
    @Test func hostedSignedInViewLoadsLibrary() async throws {
        let api = RecordingAPI()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: SignedInLibrary(client: api))
        window.orderBack(nil)
        defer { window.close() }
        for _ in 0..<50 where api.pageCalls == 0 {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(api.statsCalls == 1)
        #expect(api.pageCalls == 1)
    }

    /// Without this the app under test would sign in with the saved key and call the real server.
    @Test func hostAppDoesNotRestoreUnderTest() {
        #expect(KarakeepApp.isHostingTests)
    }

    /// Choosing a row in the real sidebar loads that list.
    @Test func selectingAListLoadsIt() async throws {
        let api = RecordingAPI()
        // Fold state must not come from what the person running the tests last folded.
        let defaults = try #require(UserDefaults(suiteName: "karakeep.tests"))
        defaults.removePersistentDomain(forName: "karakeep.tests")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SignedInLibrary(client: api).defaultAppStorage(defaults))
        window.orderBack(nil)
        defer { window.close() }

        // All, Favourites, Archive, Highlights, the rule, the "Lists" header, then the one list.
        var sidebar: NSTableView?
        for _ in 0..<50 where sidebar == nil {
            try await Task.sleep(for: .milliseconds(100))
            sidebar = window.contentView.flatMap { tables(in: $0) }?.first { $0 is NSOutlineView && $0.numberOfRows == 7 }
        }
        let table = try #require(sidebar)
        table.selectRowIndexes([6], byExtendingSelection: false)
        for _ in 0..<50 where api.listsAsked.isEmpty {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(api.listsAsked == ["l1"])
        #expect(api.pageCalls == 1)
    }

    private func tables(in view: NSView) -> [NSTableView] {
        ((view as? NSTableView).map { [$0] } ?? []) + view.subviews.flatMap { tables(in: $0) }
    }
}
