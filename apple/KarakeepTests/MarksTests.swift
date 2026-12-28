import AppKit
import KarakeepKit
import SwiftUI
import Testing
@testable import Karakeep

/// Favourites and the Archive in the real window, which never comes to the front.
@MainActor @Suite(.serialized) struct MarksTests {
    @Test func theyShowInEveryPane() async throws {
        let library = PreviewSession.makeLibrary()
        await library.load()
        let defaults = try #require(UserDefaults(suiteName: "karakeep.tests"))
        defaults.removePersistentDomain(forName: "karakeep.tests")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 640),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: HStack(spacing: 0) {
            // A real sidebar's material can't be drawn into a picture.
            SidebarView(library: library).frame(width: 220).scrollContentBackground(.hidden).background(Color.kk.paperSunk)
            BookmarkListView(library: library).frame(width: 320)
            Page(library: library)
        }
        .environment(\.webSource, .sample).defaultAppStorage(defaults))
        window.setContentSize(NSSize(width: 1100, height: 640))
        window.orderBack(nil)
        defer { window.close() }
        library.selectedBookmarkID = PreviewBookmarks.article.id
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: name)
            try await Task.sleep(for: .milliseconds(600))
            try picture(window, "favourite \(name.rawValue)")
        }
        window.appearance = NSAppearance(named: .aqua)
        await library.setArchived(PreviewBookmarks.article, true)
        try await Task.sleep(for: .milliseconds(500))
        try picture(window, "archived")
        #expect(library.selectedBookmark?.archived == true)
        #expect(!library.bookmarks.contains { $0.id == PreviewBookmarks.article.id })
    }

    private struct Page: View {
        let library: Library
        @State private var images = ImageCache()

        var body: some View {
            ScrollView {
                if let bookmark = library.selectedBookmark { DetailColumn(bookmark: bookmark, library: library, images: images) }
            }
            .frame(maxWidth: .infinity)
            .background(Color.kk.paperRaised)
        }
    }

    private func picture(_ window: NSWindow, _ name: String) throws {
        let view = try #require(window.contentView)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        Attachment.record(try #require(image.representation(using: .png, properties: [:])), named: "\(name).png")
    }
}
