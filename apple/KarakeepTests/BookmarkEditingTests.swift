import AppKit
import KarakeepKit
import SwiftUI
import Testing
@testable import Karakeep

/// The note, tags and lists of a Details page, in a window that never comes to the front.
@MainActor @Suite(.serialized) struct BookmarkEditingTests {
    private let tags = [Tag(id: "1", name: "typography", numBookmarks: 9), Tag(id: "2", name: "art", numBookmarks: 5),
                        Tag(id: "3", name: "party", numBookmarks: 4), Tag(id: "4", name: "Artists", numBookmarks: 2)]

    private func names(_ text: String, first: Set<String> = []) -> [String] {
        TagOption.options(for: text, among: tags, first: first).map { ($0.isNew ? "+" : "") + $0.tag.name }
    }

    @Test func theLikeliestTagIsFirst() {
        #expect(names("", first: ["3"]) == ["party", "typography", "art", "Artists"])
        #expect(names(" #ART") == ["art", "Artists", "party"])
        #expect(names("arti") == ["Artists", "+arti"])
        #expect(names("rt") == ["+rt", "art", "party", "Artists"])
        #expect(names("#") == names(""))
    }

    @Test func theyAreOnEveryPage() async throws {
        let library = PreviewSession.makeLibrary()
        await library.load()
        for (name, bookmark) in [("all", PreviewBookmarks.everything), ("none", PreviewBookmarks.link)] {
            library.selectedBookmarkID = bookmark.id
            let window = show(Sections(library: library))
            defer { window.close() }
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                window.appearance = NSAppearance(named: appearance)
                try await Task.sleep(for: .milliseconds(400))
                try picture(window, "\(name) \(appearance.rawValue)")
            }
            #expect(library.listIDs(of: bookmark.id) == (name == "all" ? ["l2", "l4"] : []))
        }
    }

    /// One the server refused is open to be saved again.
    @Test func aRefusedNoteIsOpenAgain() async throws {
        let library = Library(client: PreviewAPI(result: .failure(.unreachable), libraryError: .unreachable))
        await library.setNote(PreviewBookmarks.everything, "What I had written.\n\nAll of it.")
        #expect(library.actionFailure?.action == .note)
        let window = show(BookmarkNote(bookmark: PreviewBookmarks.everything, library: library).padding(32))
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(400))
        try picture(window, "note")
        #expect(textView(in: window.contentView!)?.string == "What I had written.\n\nAll of it.")

        // Typed quicker than it is drawn, none is lost. Leaving the page then saves it.
        let editor = try #require(textView(in: window.contentView!))
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        for letter in " And more" {
            editor.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(editor.string == "What I had written.\n\nAll of it. And more")
        window.contentView = nil
        // There is none while it is being saved, which on a busy Mac can take a while.
        for _ in 0..<100 where library.unsavedNote(of: PreviewBookmarks.everything.id)?.hasSuffix("more") != true {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(library.unsavedNote(of: PreviewBookmarks.everything.id) == "What I had written.\n\nAll of it. And more")
    }

    @Test func theChooserListsTheTags() async throws {
        let library = PreviewSession.makeLibrary()
        await library.load()
        let window = show(TagChooser(bookmark: PreviewBookmarks.everything, library: library))
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(400))
        try picture(window, "chooser")
    }

    private struct Sections: View {
        let library: Library

        var body: some View {
            if let bookmark = library.selectedBookmark {
                VStack(alignment: .leading, spacing: 24) { DetailSections(bookmark: bookmark, library: library) }.padding(32)
            }
        }
    }

    private func textView(in view: NSView) -> NSTextView? {
        view as? NSTextView ?? view.subviews.lazy.compactMap { textView(in: $0) }.first
    }

    private func show(_ view: some View) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.kk.paperRaised))
        hosting.sizingOptions = []
        window.contentView = hosting
        window.setContentSize(NSSize(width: 560, height: 640))
        window.orderBack(nil)
        return window
    }

    private func picture(_ window: NSWindow, _ name: String) throws {
        let view = try #require(window.contentView)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        Attachment.record(try #require(image.representation(using: .png, properties: [:])), named: "\(name).png")
    }
}
