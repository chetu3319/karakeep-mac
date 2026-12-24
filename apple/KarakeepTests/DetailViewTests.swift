import AppKit
import SwiftUI
import Testing
import KarakeepKit
@testable import Karakeep

/// The preview stub, noting which assets are asked for.
private final class CountingAPI: KarakeepAPI, @unchecked Sendable {
    private let base = PreviewAPI(result: .success(User(id: "u", name: "T", email: nil)))
    private let lock = NSLock()
    private var _asked: [String] = []
    var asked: [String] { lock.withLock { _asked } }

    func assetData(id: String) async throws(KarakeepError) -> Data {
        lock.withLock { _asked.append(id) }
        return try await base.assetData(id: id)
    }

    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] { [] }
    func pdfData(id: String) async throws(KarakeepError) -> Data { throw .server(status: 404) }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight { throw .server(status: 404) }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        throw .server(status: 404)
    }
    func deleteHighlight(id: String) async throws(KarakeepError) {}
    func me() async throws(KarakeepError) -> User { try await base.me() }
    func stats() async throws(KarakeepError) -> UserStats { try await base.stats() }
    func lists() async throws(KarakeepError) -> [BookmarkList] { try await base.lists() }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { try await base.tags() }
    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        try await base.bookmarks(cursor: cursor, limit: limit, archived: archived, favourited: favourited)
    }
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        try await base.bookmarks(inList: id, cursor: cursor, limit: limit)
    }
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        try await base.bookmarks(withTag: id, cursor: cursor, limit: limit)
    }
}

@MainActor @Suite struct DetailViewTests {
    @Test func previewsCoverEveryKind() {
        let kinds = PreviewBookmarks.all.map(\.kind)
        for kind: Bookmark.Kind in [.article, .link, .pdf, .image, .file, .note] {
            #expect(kinds.contains(kind), "\(kind)")
        }
    }

    /// A child that cannot shrink would make the column report more than it was offered.
    @Test(arguments: [400.0, 900.0]) func everyBookmarkFitsTheColumn(width: Double) async {
        let library = PreviewSession.makeLibrary()
        await library.load()
        // The text column and its margins.
        let limit = min(width, 680 + 2 * Metrics.space8)
        for bookmark in PreviewBookmarks.all {
            let column = DetailColumn(bookmark: bookmark, library: library, images: ImageCache())
            let size = NSHostingController(rootView: column).sizeThatFits(in: CGSize(width: width, height: 100_000))
            #expect(size.width <= limit, "\(bookmark.id) at \(width): \(size.width)")
            #expect(size.height > 100, "\(bookmark.id)")
        }
    }

    @Test(arguments: [400.0, 900.0]) func everyBookmarkLaysOutInTheWindow(width: Double) async throws {
        let library = PreviewSession.makeLibrary()
        await library.load()
        let window = window(DetailView(library: library), width: width)
        defer { window.close() }
        for bookmark in library.bookmarks {
            library.selectedBookmarkID = bookmark.id
            try await Task.sleep(for: .milliseconds(50))
            window.contentView?.layoutSubtreeIfNeeded()
            #expect(window.contentView?.frame.width == CGFloat(width), "\(bookmark.id)")
        }
    }

    @Test func choosingABookmarkWithAPictureAsksForItOnce() async throws {
        let api = CountingAPI()
        let library = Library(client: api)
        await library.load()
        let window = window(DetailView(library: library), width: 700)
        defer { window.close() }
        #expect(api.asked.isEmpty)

        library.selectedBookmarkID = PreviewBookmarks.article.id
        for _ in 0..<50 where api.asked.isEmpty {
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(500))
        // Away and back: the picture comes from the cache.
        library.selectedBookmarkID = PreviewBookmarks.note.id
        try await Task.sleep(for: .milliseconds(300))
        library.selectedBookmarkID = PreviewBookmarks.article.id
        try await Task.sleep(for: .milliseconds(500))
        #expect(api.asked == ["picture-article"])
    }

    @Test func aPictureThatFailsLeavesNoGap() async throws {
        let library = PreviewSession.makeLibrary()
        func bookmark(picture: String?) -> Bookmark {
            Bookmark(id: "x", createdAt: .now, title: "T", content: .link(LinkContent(
                url: URL(string: "https://example.test/x")!, imageAssetId: picture)))
        }
        func column(_ picture: String?) -> NSHostingView<some View> {
            NSHostingView(rootView: DetailColumn(bookmark: bookmark(picture: picture), library: library,
                                                 images: ImageCache()).frame(width: 600))
        }
        let plain = column(nil).fittingSize.height
        let host = column("missing")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 700),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        // Within rounding: a gap left behind would add at least the 24 pt spacing.
        func matches() -> Bool { abs(host.fittingSize.height - plain) < 4 }
        for _ in 0..<50 where !matches() {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(matches(), "\(host.fittingSize.height) vs \(plain)")
    }

    @Test func picturesAreDownsampled() async throws {
        let data = try await PreviewAPI(result: .success(PreviewSession.user)).assetData(id: "picture-large")
        let image = try #require(await ImageCache.decode(data))
        #expect(max(image.width, image.height) == 1400)
    }

    @Test func junkIsNotAPicture() async {
        #expect(await ImageCache.decode(Data("not a picture".utf8)) == nil)
    }

    private func window(_ view: some View, width: Double) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 700),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // Not the tab last chosen by the person running the tests: Web would contact the invented sites.
        let defaults = UserDefaults(suiteName: "karakeep.tests.detail")!
        defaults.removePersistentDomain(forName: "karakeep.tests.detail")
        let host = NSHostingView(rootView: view.defaultAppStorage(defaults))
        host.sizingOptions = []
        window.contentView = host
        window.setContentSize(NSSize(width: width, height: 700))
        window.orderBack(nil)
        return window
    }
}
