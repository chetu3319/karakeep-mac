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

    /// Edit opens the card, ⌘Return saves it, and leaving the page saves too.
    @Test(arguments: [true, false])
    func aSavedNoteIsRewrittenOnItsCard(byLeaving: Bool) async throws {
        let library = PreviewSession.makeLibrary()
        await library.load()
        library.selectedBookmarkID = PreviewBookmarks.note.id
        let window = show(NotePage(library: library))
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(400))
        try picture(window, "note read")
        #expect(textView(in: window.contentView!) == nil)
        window.contentView = hosting(NotePage(library: library, editing: true))
        for _ in 0..<60 where window.contentView.flatMap(textView(in:)) == nil { try await Task.sleep(for: .milliseconds(50)) }
        let editor = try #require(textView(in: window.contentView!))
        #expect(editor.string == "Ask about the reading list export\nand the shelf order")
        editor.insertText("\n\nAnd the labels", replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: appearance)
            try await Task.sleep(for: .milliseconds(300))
            try picture(window, "note edited \(appearance.rawValue)")
        }
        if byLeaving {
            window.contentView = nil
        } else {
            let save = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                isARepeat: false, keyCode: 36))
            #expect(window.performKeyEquivalent(with: save))
        }
        let text = "Ask about the reading list export\nand the shelf order\n\nAnd the labels"
        for _ in 0..<100 where library.selectedBookmark?.content != .text(TextContent(text: text)) {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(library.selectedBookmark?.content == .text(TextContent(text: text)))
        #expect(library.actionFailure == nil)
    }

    /// The whole column, with its card open if asked.
    private struct NotePage: View {
        let library: Library
        var editing = false

        var body: some View {
            if let bookmark = library.selectedBookmark {
                DetailColumn(bookmark: bookmark, library: library, images: ImageCache(), isEditing: editing)
            }
        }
    }

    /// With nothing open behind it, and then sharing the page's own highlights.
    @Test(arguments: [false, true])
    func aHighlightsNoteIsChangedOnDetails(pageIsOpen: Bool) async throws {
        let library = PreviewSession.makeLibrary()
        await library.load()
        library.selectedBookmarkID = PreviewBookmarks.pdf.id
        let shelf = ReaderShelf()
        let page = pageIsOpen ? shelf.reader(for: PDFFile(bookmarkID: PreviewBookmarks.pdf.id, assetID: "a1"), library: library) : nil
        let keeper = shelf.keeper(for: PreviewBookmarks.pdf.id, library: library)
        #expect((keeper === page) == pageIsOpen)
        keeper.loadHighlights()
        for _ in 0..<60 where keeper.marks.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(keeper.marks.count == 3)

        let window = show(ScrollView { BookmarkHighlights(keeper: keeper).padding(32) })
        defer { window.close() }
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: appearance)
            try await Task.sleep(for: .milliseconds(300))
            try picture(window, "highlights \(appearance.rawValue)")
        }
        keeper.setNote("Checked, and it holds.", of: "h2")
        for _ in 0..<60 where keeper.hasUnsaved || keeper.isSaving { try await Task.sleep(for: .milliseconds(50)) }
        #expect(keeper.marks.first { $0.id == "h2" }?.stored?.note == "Checked, and it holds.")
        if let page { #expect(page.marks.first { $0.id == "h2" }?.note == "Checked, and it holds.") }
        shelf.leaveDetails(keeper)
        for _ in 0..<60 where !shelf.keepers.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(shelf.keepers.isEmpty)
    }

    /// The page may have asked for its highlights before the note was handed over, as Details goes in no set order.
    @Test func aNoteLeftOpenReachesThePageOpenedNext() async throws {
        let shelf = ReaderShelf()
        let library = PreviewSession.makeLibrary()
        let keeper = shelf.keeper(for: "b3", library: library)
        keeper.loadHighlights()
        for _ in 0..<60 where keeper.marks.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        let page = shelf.reader(for: PDFFile(bookmarkID: "b3", assetID: "a1"), library: library)
        page.loadHighlights()
        for _ in 0..<60 where page.marks.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        shelf.leaveDetails(keeper)
        keeper.setNote("Hang it indoors.", of: "h5")
        for _ in 0..<60 where page.marks.first(where: { $0.id == "h5" })?.note == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(page.marks.first { $0.id == "h5" }?.note == "Hang it indoors.")
        #expect(shelf.keeper(for: "b3", library: library) === page)
    }

    /// Coming back before it is saved finds the same one, with what was written.
    @Test func aHighlightsNoteStillSavingIsKept() async throws {
        let shelf = ReaderShelf()
        let library = PreviewSession.makeLibrary()
        let keeper = shelf.keeper(for: "b3", library: library)
        keeper.loadHighlights()
        for _ in 0..<60 where keeper.marks.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        keeper.setNote("Written on the way out.", of: "h2")
        shelf.leaveDetails(keeper)
        #expect(shelf.keeper(for: "b3", library: library) === keeper)
        #expect(keeper.marks.first { $0.id == "h2" }?.note == "Written on the way out.")
        for _ in 0..<60 where !shelf.keepers.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(shelf.keepers.isEmpty)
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
        window.contentView = hosting(view)
        window.setContentSize(NSSize(width: 560, height: 640))
        window.orderBack(nil)
        return window
    }

    private func hosting(_ view: some View) -> NSView {
        let hosting = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.kk.paperRaised))
        hosting.sizingOptions = []
        return hosting
    }

    private func picture(_ window: NSWindow, _ name: String) throws {
        let view = try #require(window.contentView)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        Attachment.record(try #require(image.representation(using: .png, properties: [:])), named: "\(name).png")
    }
}
