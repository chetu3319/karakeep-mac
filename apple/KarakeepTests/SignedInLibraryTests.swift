import AppKit
import SwiftUI
import Testing
import KarakeepKit
@testable import Karakeep

private final class RecordingAPI: KarakeepAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var _stats = 0, _pages = 0
    var statsCalls: Int { lock.withLock { _stats } }
    var pageCalls: Int { lock.withLock { _pages } }

    func me() async throws(KarakeepError) -> User { User(id: "u", name: "T", email: nil) }
    func stats() async throws(KarakeepError) -> UserStats {
        lock.withLock { _stats += 1 }
        return UserStats(numBookmarks: 3, numFavorites: 0, numArchived: 0, numTags: 0, numLists: 0, numHighlights: 0)
    }
    func lists() async throws(KarakeepError) -> [BookmarkList] { [] }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { [] }
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: [], nextCursor: nil)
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
}
