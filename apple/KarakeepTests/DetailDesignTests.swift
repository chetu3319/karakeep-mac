import AppKit
import KarakeepKit
import SwiftUI
import Testing
import WebKit
@testable import Karakeep

private func link(_ address: String, title: String? = nil, picture: String? = nil, favicon: String? = nil) -> Bookmark {
    Bookmark(id: address, createdAt: .now, title: title, content: .link(LinkContent(
        url: URL(string: address)!, imageAssetId: picture, favicon: favicon.flatMap(URL.init(string:)))))
}

@MainActor @Suite struct DetailDesignTests {
    @Test func eachTypeOfLinkHasItsDesign() {
        func name(_ address: String) -> String {
            switch DetailDesign(link(address)) {
            case .general: "general"
            case .paper: "paper"
            case .video(let video): video.site.rawValue
            case .post(let post): post.site.rawValue
            }
        }
        #expect(name("https://www.pi.website/blog/pi1") == "general")
        #expect(name("https://arxiv.org/abs/1706.03762") == "paper")
        #expect(name("https://youtu.be/preview0000") == "YouTube")
        #expect(name("https://vimeo.com/123456") == "Vimeo")
        #expect(name("https://x.com/someone/status/20") == "X")
        #expect(name("https://x.com/someone") == "general")
        #expect(DetailDesign(PreviewBookmarks.note) == .general)
        // An upload is a paper only once arXiv's stamp has been read on it.
        #expect(DetailDesign(PreviewBookmarks.pdf) == .general)
        #expect(DetailDesign(PreviewBookmarks.pdf, paper: PreviewPaper.paper) == .paper(PreviewPaper.paper.id))
    }

    @Test func picturesAreShownWhole() {
        func fitted(_ width: CGFloat, _ height: CGFloat, in column: CGFloat = 584) -> CGSize {
            WholePicture(size: CGSize(width: width, height: height), maxHeight: 360).fitted(in: column)
        }
        #expect(fitted(1168, 612) == CGSize(width: 584, height: 306))
        // A tall one is as high as allowed; a small one is not blown up.
        #expect(fitted(800, 1600) == CGSize(width: 180, height: 360))
        #expect(fitted(200, 100) == CGSize(width: 200, height: 100))
        #expect(fitted(0, 100) == .zero)
    }

    @Test func addressesInAPostCanBeClicked() {
        func links(_ text: String) -> [String] { text.withLinks.runs.compactMap { $0.link?.absoluteString } }
        #expect(links("Notes 🗺️ at https://example.org/folds, and more") == ["https://example.org/folds"])
        #expect(links("Cut short: example.org/a-long-na… here").isEmpty)
        #expect(links("Write to a@example.org").isEmpty)
        #expect(String("a https://example.org b".withLinks.characters) == "a https://example.org b")
    }

    /// Choosing a video must not contact its site's player: that waits for the play key.
    @Test func aVideoIsNotLoadedBeforePlay() async throws {
        let window = try await show(PreviewBookmarks.video, details: nil, height: 900)
        defer { window.close() }
        func webView(in view: NSView) -> NSView? {
            view is WKWebView ? view : view.subviews.lazy.compactMap(webView).first
        }
        #expect(window.contentView.flatMap(webView) == nil)
    }

    /// Real pages, drawn as the app draws them, for looking at. See `apple/README.md`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DETAIL_SHOTS"] != nil))
    func pictures() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let details = LinkDetailsService(directory: directory)
        let pages = [
            "page": "https://www.pi.website/blog/pi1", "video": "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            "vimeo": "https://vimeo.com/76979871", "x": "https://x.com/Interior/status/463440424141459456",
            "bluesky": "https://bsky.app/profile/bsky.app/post/3l6oveex3ii2l",
            "mastodon": "https://mastodon.social/@Gargron/100254678717223630", "github": "https://github.com/swiftlang/swift",
            "instagram": "https://www.instagram.com/p/CUbHfhpswxt/",
            "x-tall": "https://x.com/ApoStructura/status/2135783084335448267",
        ]
        var bookmarks = pages.map { ($0.key, link($0.value)) }
        bookmarks += [("saved", PreviewBookmarks.everything), ("image", PreviewBookmarks.image), ("note", PreviewBookmarks.note),
                      ("pdf", PreviewBookmarks.pdf), ("long", PreviewBookmarks.long)]
        for (name, bookmark) in bookmarks {
            let isReal = pages[name] != nil
            let window = try await show(bookmark, details: isReal ? details : nil, height: 1000)
            defer { window.close() }
            if isReal { _ = await details.details(for: bookmark) }
            try await Task.sleep(for: .seconds(1))
            let view = try #require(window.contentView)
            for dark in [false, true] {
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                try await Task.sleep(for: .milliseconds(300))
                let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: bitmap)
                Attachment.record(try #require(bitmap.representation(using: .png, properties: [:])),
                                  named: "\(name)-\(dark ? "dark" : "light").png")
            }
        }
    }

    /// The real players accept the page they are put in and start by themselves. Silent.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DETAIL_SHOTS"] != nil),
          arguments: ["https://youtu.be/dQw4w9WgXcQ", "https://www.youtube.com/shorts/tPEE9ZwTmy0", "https://vimeo.com/76979871"])
    func playersPlay(address: String) async throws {
        let video = try #require(VideoLink(URL(string: address)!))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 616, height: 346), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: VideoPlayer(video: video) {})
        window.orderBack(nil)
        defer { window.close() }
        func webView(in view: NSView) -> WKWebView? {
            view as? WKWebView ?? view.subviews.lazy.compactMap(webView).first
        }
        try await Task.sleep(for: .milliseconds(100))
        let player = try #require(window.contentView.flatMap(webView))
        let mute = Selector(("_setPageMuted:"))
        try #require(player.responds(to: mute))
        typealias Mute = @convention(c) (AnyObject, Selector, UInt) -> Void
        unsafeBitCast(player.method(for: mute), to: Mute.self)(player, mute, 1)
        var isPlaying = false
        for _ in 0..<40 where !isPlaying {
            try await Task.sleep(for: .milliseconds(500))
            isPlaying = await player.requestMediaPlaybackState() == .playing
        }
        try await Task.sleep(for: .seconds(2))
        let shot = try await player.takeSnapshot(configuration: nil)
        if let tiff = shot.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            Attachment.record(png, named: "player-\(video.site.rawValue)-\(video.id).png")
        }
        #expect(isPlaying)
    }

    private func show(_ bookmark: Bookmark, details: (any LinkDetailsProviding)?, height: CGFloat) async throws -> NSWindow {
        let library = PreviewSession.makeLibrary()
        let column = DetailColumn(bookmark: bookmark, library: library, images: ImageCache())
            .frame(width: 680, height: height, alignment: .top)
            .background(Color.kk.paperRaised)
            .environment(\.linkDetails, details)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: height), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: column)
        window.orderBack(nil)
        try await Task.sleep(for: .milliseconds(300))
        return window
    }
}
