import AppKit
import KarakeepKit
import PDFKit
import SwiftUI
import Testing
@testable import Karakeep

@MainActor @Suite(.serialized) struct ContentsPopoverTests {
    private func library(_ file: Data) async -> Library {
        let library = Library(client: PDFAPI(file))
        await library.load()
        library.selectedBookmarkID = "b3"
        return library
    }

    private func window(_ library: Library, tab: DetailTab = .web) async throws -> NSWindow {
        let defaults = try #require(UserDefaults(suiteName: "karakeep.tests.contents.\(UUID().uuidString)"))
        defaults.set(tab.rawValue, forKey: DetailTab.storageKey)
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 1100, height: 660),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: LibraryView(library: library).defaultAppStorage(defaults))
        host.sizingOptions = []
        host.sceneBridgingOptions = .all
        window.contentViewController = host
        window.setContentSize(NSSize(width: 1100, height: 660))
        window.orderBack(nil)
        return window
    }

    private func pages(in window: NSWindow) -> MarkedPDFView? {
        func find(_ view: NSView) -> MarkedPDFView? { view as? MarkedPDFView ?? view.subviews.lazy.compactMap(find).first }
        return window.contentView.flatMap(find)
    }

    private func button(in window: NSWindow) -> NSToolbarItem? { window.toolbar?.visibleItems?.first { $0.label == "Contents" } }

    private func popover(of window: NSWindow) -> NSWindow? { window.childWindows?.first { $0.className.contains("Popover") } }

    private func press(_ item: NSToolbarItem?) throws {
        let menu = try #require(item?.menuFormRepresentation)
        #expect(NSApp.sendAction(try #require(menu.action), to: menu.target, from: menu))
    }

    @Test func theButtonOpensTheListAndASectionClosesIt() async throws {
        let window = try await window(library(PreviewPDF.sample))
        defer { window.close() }
        try await wait("button") { button(in: window) != nil }
        try await Task.sleep(for: .milliseconds(500))
        try press(button(in: window))
        try await wait("list") { popover(of: window) != nil }
        let view = try #require(pages(in: window)), reader = try #require(view.reader)
        #expect(reader.contents.isOpen)
        let section = try #require(reader.contents.sections.first { $0.title == "Keeping paper" })
        reader.contents.go(to: section)
        try await wait("closed") { popover(of: window) == nil }
        try await wait("at the top") {
            guard let (page, line) = view.lines(of: section.words).first else { return false }
            // Under the toolbar, which lies over the pages.
            let under = window.contentLayoutRect.maxY - view.convert(view.convert(line, from: page), to: nil).maxY
            return abs(under - PDFReader.headingGap) < 2
        }
        #expect(reader.wayBack?.page == 0)
        #expect(view.document?.page(at: section.place.page)?.annotations.contains { $0 is DarkFill } == true)
    }

    /// Down marks the section being read, or the first, then the next; Return goes there.
    @Test func theKeysChooseASection() async throws {
        let window = try await window(library(PreviewPDF.sample))
        defer { window.close() }
        try await wait("button") { button(in: window) != nil }
        try await Task.sleep(for: .milliseconds(500))
        let reader = try #require(pages(in: window)?.reader)
        reader.contents.open()
        try await wait("list") { popover(of: window) != nil }
        let list = try #require(popover(of: window)), here = try #require(reader.contents.hereID ?? reader.contents.sections.first?.id)
        try await Task.sleep(for: .milliseconds(300))
        for (code, letters) in [(125, "\u{F701}"), (125, "\u{F701}"), (36, "\r")] as [(UInt16, String)] {
            list.sendEvent(try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: code == 125 ? [.function, .numericPad] : [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: list.windowNumber, context: nil, characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code)))
            try await Task.sleep(for: .milliseconds(80))
        }
        #expect(!reader.contents.isOpen)
        guard case .top(let place, _)? = reader.sight?.place else { Issue.record("nowhere"); return }
        #expect(place == reader.contents.sections[here + 1].place)
    }

    @Test func noButtonWithoutSectionsNorBesideDetails() async throws {
        let without = try await window(library(PreviewPDF.data(PreviewPDF.pages)))
        defer { without.close() }
        try await wait("read") { pages(in: without)?.reader?.text != nil }
        try await Task.sleep(for: .milliseconds(400))
        #expect(button(in: without) == nil)
        let details = try await window(library(PreviewPDF.sample), tab: .details)
        defer { details.close() }
        try await Task.sleep(for: .milliseconds(400))
        #expect(button(in: details) == nil)
    }

    /// To the very point the pane was at, also when zoomed in.
    @Test func backIsWhereTheReaderWas() async throws {
        let window = try await window(library(PreviewPDF.sample))
        defer { window.close() }
        try await wait("sections") { pages(in: window)?.reader?.contents.sections.isEmpty == false }
        let view = try #require(pages(in: window)), reader = try #require(view.reader)
        let clip = try #require(view.documentView?.enclosingScrollView?.contentView)
        view.scaleFactor *= 2.5
        try await Task.sleep(for: .milliseconds(200))
        clip.scroll(to: CGPoint(x: clip.bounds.minX + 60, y: clip.bounds.minY + (clip.isFlipped ? 90 : -90)))
        try await Task.sleep(for: .milliseconds(100))
        let before = clip.bounds.origin
        reader.contents.go(to: try #require(reader.contents.sections.last))
        try await wait("gone") { abs(clip.bounds.minY - before.y) > 200 }
        reader.goBack()
        try await wait("back") { abs(clip.bounds.minY - before.y) < 2 && abs(clip.bounds.minX - before.x) < 2 }
        #expect(reader.wayBack == nil)
    }

    @Test func theMenuKnowsWhetherThereIsAList() async throws {
        let reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"), library: await library(PreviewPDF.sample),
                               explaining: StandInExplainer(), keepingLines: SectionLineStore(folder: nil))
        #expect(!HighlightActions(reader).hasContents)
        reader.load()
        try await wait("sections") { !reader.contents.sections.isEmpty }
        #expect(HighlightActions(reader).hasContents)
    }

    @Test func theSampleHasPartsAndReferences() async throws {
        let reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"), library: await library(PreviewPDF.sample),
                               explaining: SampleExplainModel { true }, keepingLines: SectionLineStore(folder: nil))
        reader.load()
        try await wait("sections") { !reader.contents.sections.isEmpty }
        let sections = reader.contents.sections
        #expect(sections.map(\.title) == ["A field guide to paper", "Weight", "Keeping paper", "Maps", "References"])
        #expect(sections.map(\.level) == [0, 1, 0, 1, 0] && sections.map(\.place.page) == [0, 0, 1, 1, 2])
        reader.contents.open()
        try await wait("lines") { reader.contents.phase == .ready }
        let written = reader.contents.lines.keys.sorted()
        #expect(written == [0, 1, 2, 3], "\(sections.map(\.text))")
        #expect(reader.contents.lines.values.allSatisfy { $0.contains("ample line") })
    }

    @Test func whatIsSaidAtTheFoot() {
        func foot(_ error: ExplainError) -> String { error.contentsMessage }
        #expect(foot(.noKey) == "Add your Gemini key to see a line on each section." && ExplainError.noKey.contentsRemedy == .key("Add key"))
        #expect(foot(.keyRefused) == "Gemini didn't accept your key." && ExplainError.keyRefused.contentsRemedy == .key("Change key"))
        #expect(foot(.limitReached) == "Gemini's limit is reached. Try again later.")
        #expect(foot(.offline) == "Can't reach Gemini. Check your connection.")
        for error in [ExplainError.tooLong, .declined, .failed] {
            #expect(foot(error) == "Couldn't summarise the sections." && error.contentsRemedy == .retry)
        }
        #expect(ExplainError.limitReached.contentsRemedy == .retry && ExplainError.offline.contentsRemedy == .retry)
    }

    @Test func theArrowsStopAtTheEnds() {
        #expect(ContentsPopover.next(after: nil, by: 1, of: [0, 1, 2], here: 1) == 1)
        #expect(ContentsPopover.next(after: nil, by: 1, of: [0, 1, 2], here: nil) == 0)
        #expect(ContentsPopover.next(after: 1, by: 1, of: [0, 1, 2], here: 0) == 2)
        #expect(ContentsPopover.next(after: 2, by: 1, of: [0, 1, 2], here: 0) == 2)
        #expect(ContentsPopover.next(after: 0, by: -1, of: [0, 1, 2], here: 0) == 0)
    }
}
