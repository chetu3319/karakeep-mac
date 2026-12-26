import AppKit
import SwiftUI
import Testing
import KarakeepKit
@testable import Karakeep

/// Answers with the same details for every bookmark, noting which were asked about.
private final class StubDetails: LinkDetailsProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var _asked: [Bookmark.ID] = []
    private let answer: LinkDetails?
    var asked: [Bookmark.ID] { lock.withLock { _asked } }

    init(_ answer: LinkDetails?) { self.answer = answer }

    func details(for bookmark: Bookmark) async -> LinkDetails? {
        lock.withLock { _asked.append(bookmark.id) }
        return answer
    }
}

@MainActor @Suite struct LinkFillTests {
    private let bare = Bookmark(id: "bare", createdAt: .now, content: .link(LinkContent(
        url: URL(string: "https://example.test/x")!)))

    private func picture() async throws -> Data {
        try await PreviewAPI(result: .success(PreviewSession.user)).assetData(id: "picture")
    }

    private func show(_ bookmark: Bookmark, _ details: any LinkDetailsProviding) -> (NSWindow, NSHostingView<some View>) {
        let host = NSHostingView(rootView: DetailColumn(bookmark: bookmark, library: PreviewSession.makeLibrary(), images: ImageCache())
            .frame(width: 600)
            .environment(\.linkDetails, details))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 700),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        return (window, host)
    }

    @Test func aFoundPictureTakesTheSavedPicturesPlace() async throws {
        let stub = StubDetails(LinkDetails(picture: try await picture()))
        let (window, host) = show(bare, stub)
        defer { window.close() }
        let before = host.fittingSize.height
        // The 2:1 picture, as wide as the card has room for, and the 16 pt under it.
        let height = (600 - 2 * Metrics.space8 - 2 * Metrics.space4) / 2
        // And the line that then divides the picture from the facts: a bare link's card doesn't start with one.
        let rule = Dots.sub.dotSize + Metrics.space2
        func arrived() -> Bool { abs(host.fittingSize.height - before - height - Metrics.space4 - rule) < 1 }
        for _ in 0..<50 where !arrived() { try await Task.sleep(for: .milliseconds(100)) }
        #expect(arrived(), "\(before) to \(host.fittingSize.height)")
        #expect(stub.asked == ["bare"])
    }

    @Test func aFoundIconMovesNothing() async throws {
        let stub = StubDetails(LinkDetails(icon: try await picture()))
        let (window, host) = show(bare, stub)
        defer { window.close() }
        let before = host.fittingSize.height
        for _ in 0..<50 where stub.asked.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(500))
        #expect(abs(host.fittingSize.height - before) < 1)
    }

    @Test func findingNothingChangesNothing() async throws {
        let stub = StubDetails(nil)
        let (window, host) = show(bare, stub)
        defer { window.close() }
        let before = host.fittingSize.height
        for _ in 0..<50 where stub.asked.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(host.fittingSize.height == before)
    }

    @Test func aPostsPicturesAreDrawnAndItsBytesLetGo() async throws {
        let picture = try await picture()
        let post = PostDetails(author: "Rowan", text: "Words", avatar: picture, pictures: [picture, Data("junk".utf8), picture])
        let fill = try #require(await LinkFill.make(LinkDetails(post: post), for: bare))
        #expect(fill.avatar != nil && fill.postPictures.count == 2)
        #expect(fill.details == LinkDetails(post: PostDetails(author: "Rowan", text: "Words")))
    }

    /// Coming back must not make the column jump again.
    @Test func aFillIsRememberedForTheSameBookmarkOnly() async throws {
        let fill = try #require(await LinkFill.make(LinkDetails(title: "Found"), for: bare))
        let fills = LinkFills()
        fills.keep(fill)
        #expect(fills[bare] === fill)
        // Since saved in Karakeep: what was found no longer applies.
        let saved = Bookmark(id: "bare", createdAt: bare.createdAt, title: "Saved", content: bare.content)
        #expect(fills[saved] == nil)
    }

    @Test func aPictureTooSmallForTheColumnIsLeftOut() async throws {
        let small = try #require(Self.png(side: 100))
        #expect(await LinkFill.make(LinkDetails(picture: small), for: bare) == nil)
        let fill = try #require(await LinkFill.make(LinkDetails(picture: small, icon: small), for: bare))
        #expect(fill.picture == nil && fill.icon != nil)
    }

    /// Tests and previews must never contact a site.
    @Test func nothingIsFetchedUnlessTheAppProvidesIt() {
        #expect(EnvironmentValues().linkDetails == nil)
        #expect(KarakeepApp.linkDetails == nil)
    }

    private static func png(side: Int) -> Data? {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
            .representation(using: .png, properties: [:])
    }
}
