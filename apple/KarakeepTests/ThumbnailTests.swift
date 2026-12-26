import AppKit
import SwiftUI
import Testing
import KarakeepKit
@testable import Karakeep

@MainActor @Suite struct ThumbnailTests {
    private let picture = Bookmark.Thumbnail(assetID: "picture-a")

    /// A red picture with a blue band across its top fifth.
    private func banded(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: height - height / 5, width: width, height: height / 5))
        let image = try #require(context.makeImage())
        return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    @Test func aPictureIsASmallSquareFromItsMiddleAndAPageFromItsTop() async throws {
        let tall = try banded(width: 1000, height: 2000)
        for (isPage, topIsBlue) in [(false, false), (true, true)] {
            let image = try #require(await Thumbnails.make(tall, isPage: isPage))
            #expect(image.width == Thumbnails.side && image.height == Thumbnails.side)
            let top = try #require(NSBitmapImageRep(cgImage: image).colorAt(x: 96, y: 10))
            #expect((top.blueComponent > 0.7) == topIsBlue, "\(top)")
        }
        // Not blown up, and never so long that it fills the memory.
        let small = try banded(width: 40, height: 60)
        #expect(await Thumbnails.make(small, isPage: false)?.width == 40)
        let strip = try #require(await Thumbnails.make(try banded(width: 50, height: 6000), isPage: false))
        #expect(strip.width <= 50)
        #expect(await Thumbnails.make(Data("no picture".utf8), isPage: false) == nil)
    }

    @Test func eachIsFetchedOnceAndKeptBetweenLaunches() async throws {
        let api = Counting()
        let library = Library(client: api)
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { Thumbnails.empty(folder) }
        let first = Thumbnails()
        #expect(await first.load(picture, from: library, folder: folder) != nil)
        #expect(await first.load(picture, from: library, folder: folder) != nil)
        #expect(api.asked == ["picture-a"])
        // As after a restart.
        #expect(await Thumbnails().load(picture, from: library, folder: folder)?.width == Thumbnails.side)
        #expect(api.asked == ["picture-a"])
        // As after signing out.
        Thumbnails.empty(folder)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(await Thumbnails().load(picture, from: library, folder: folder) != nil)
        #expect(api.asked == ["picture-a", "picture-a"])
    }

    @Test func oneTheServerLacksIsKnownToBeMissingButOneOutOfReachIsNot() async {
        let gone = Bookmark.Thumbnail(assetID: "gone")
        let thumbnails = Thumbnails()
        let api = Counting()
        #expect(await thumbnails.load(gone, from: Library(client: api), folder: nil) == nil)
        #expect(thumbnails.isMissing(gone))
        api.isOffline = true
        #expect(await thumbnails.load(picture, from: Library(client: api), folder: nil) == nil)
        #expect(!thumbnails.isMissing(picture))
    }

    @Test func anIDIsNeverAPath() {
        let folder = URL(filePath: "/tmp/thumbnails", directoryHint: .isDirectory)
        #expect(Thumbnails.file(for: "../../a/b", in: folder).deletingLastPathComponent().path == folder.path)
    }

    @Test func aRowWithAPictureIsNoTaller() {
        let library = PreviewSession.makeLibrary()
        let row = { (thumbnails: Thumbnails?) in
            NSHostingView(rootView: BookmarkRow(bookmark: PreviewBookmarks.article, library: library, thumbnails: thumbnails)
                .frame(width: 280)).fittingSize.height
        }
        #expect(row(Thumbnails()) == row(nil), "\(row(Thumbnails())) \(row(nil))")
        #expect(row(nil) > 50)
    }

    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func theListShowsThem(theme: NSAppearance.Name) async throws {
        let library = PreviewSession.makeLibrary()
        await library.load()
        library.selectedBookmarkID = PreviewBookmarks.article.id
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 860),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: theme)
        window.contentView = NSHostingView(rootView: BookmarkListView(library: library))
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(2))
        let view = try #require(window.contentView)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        Attachment.record(try #require(image.representation(using: .png, properties: [:])), named: "list \(theme.rawValue).png")
    }
}

/// The sample library, noting which assets are asked for.
private final class Counting: KarakeepAPI, @unchecked Sendable {
    private let inner = PreviewAPI(result: .failure(.unreachable))
    var asked: [String] = []
    var isOffline = false

    func assetData(id: String) async throws(KarakeepError) -> Data {
        asked.append(id)
        if isOffline { throw .unreachable }
        return try await inner.assetData(id: id)
    }
    func deleteBookmark(id: String) async throws(KarakeepError) { throw .unreachable }
    func me() async throws(KarakeepError) -> User { try await inner.me() }
    func stats() async throws(KarakeepError) -> UserStats { try await inner.stats() }
    func lists() async throws(KarakeepError) -> [BookmarkList] { try await inner.lists() }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { try await inner.tags() }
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
