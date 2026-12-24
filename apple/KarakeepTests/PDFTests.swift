import AppKit
import KarakeepKit
import PDFKit
import SwiftUI
import Testing
@testable import Karakeep

/// Answers with a given file and keeps highlights like a server would. Writes can be made to fail or wait.
final class PDFAPI: KarakeepAPI, @unchecked Sendable {
    enum Call: Equatable {
        case file, list
        case create(NewHighlight)
        case update(String, HighlightChange)
        case delete(String)
    }

    private let base = PreviewAPI(result: .success(User(id: "u", name: "T")))
    private let lock = NSLock()
    private var server: [Highlight]
    private var file: Result<Data, KarakeepError>
    private var _calls: [Call] = []
    private var failing: KarakeepError?
    private var losingReplies = false
    private var holding = false
    private var made = 0

    init(_ file: Data = PreviewPDF.data(PreviewPDF.pages), highlights: [Highlight] = []) {
        self.file = .success(file)
        server = highlights
    }

    var calls: [Call] { lock.withLock { _calls } }
    var writes: [Call] { calls.filter { $0 != .file && $0 != .list } }
    var highlights: [Highlight] { lock.withLock { server } }
    func serve(_ file: Result<Data, KarakeepError>) { lock.withLock { self.file = file } }
    /// Every write fails, and does nothing, until called again with nil.
    func fail(_ error: KarakeepError?) { lock.withLock { failing = error } }
    /// Creates happen but their replies are lost.
    func loseReplies(_ on: Bool) { lock.withLock { losingReplies = on } }
    func hold() { lock.withLock { holding = true } }
    func release() { lock.withLock { holding = false } }

    private func wait() async {
        while lock.withLock({ holding }) { await Task.detached { try? await Task.sleep(for: .milliseconds(10)) }.value }
    }

    private func note(_ call: Call) { lock.withLock { _calls.append(call) } }

    func pdfData(id: String) async throws(KarakeepError) -> Data {
        note(.file)
        return try lock.withLock { file }.get()
    }

    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] {
        note(.list)
        return lock.withLock { server.filter { $0.bookmarkId == id } }
    }

    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight {
        note(.create(new))
        await wait()
        if let error = lock.withLock({ failing }) { throw error }
        let (saved, lost) = lock.withLock {
            made += 1
            let saved = Highlight(id: "new\(made)", bookmarkId: new.bookmarkId, startOffset: new.startOffset,
                                  endOffset: new.endOffset, color: new.color, text: new.text, note: new.note,
                                  prefix: new.prefix, suffix: new.suffix)
            server.append(saved)
            return (saved, losingReplies)
        }
        if lost { throw .unreachable }
        return saved
    }

    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        note(.update(id, change))
        await wait()
        if let error = lock.withLock({ failing }) { throw error }
        let saved = lock.withLock { () -> Highlight? in
            guard let index = server.firstIndex(where: { $0.id == id }) else { return nil }
            let old = server[index]
            server[index] = Highlight(id: id, bookmarkId: old.bookmarkId, startOffset: old.startOffset, endOffset: old.endOffset,
                                      color: change.color ?? old.color, text: old.text, note: change.note ?? old.note)
            return server[index]
        }
        guard let saved else { throw .server(status: 404) }
        return saved
    }

    func deleteHighlight(id: String) async throws(KarakeepError) {
        note(.delete(id))
        await wait()
        if let error = lock.withLock({ failing }) { throw error }
        lock.withLock { server.removeAll { $0.id == id } }
    }

    func me() async throws(KarakeepError) -> User { try await base.me() }
    func stats() async throws(KarakeepError) -> UserStats { try await base.stats() }
    func lists() async throws(KarakeepError) -> [BookmarkList] { try await base.lists() }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { try await base.tags() }
    func assetData(id: String) async throws(KarakeepError) -> Data { try await base.assetData(id: id) }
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

private let pages = [
    "Alpha page one.\nThe quick brown fox jumps over the lazy dog and keeps running until the very end of this page",
    "and carries on here on page two.\nThe quick brown fox rests.",
]
private let file = PDFFile(bookmarkID: "b3", assetID: "a1")

private func stored(_ text: String, id: String = "h1", note: String? = nil, color: HighlightColor = .yellow) -> Highlight {
    Highlight(id: id, bookmarkId: "b3", startOffset: 0, endOffset: 0, color: color, text: text, note: note)
}

@MainActor private func open(_ api: PDFAPI) async throws -> PDFReader {
    let reader = PDFReader(file: file, library: Library(client: api))
    reader.load()
    try await wait("load") { reader.phase == .ready && reader.text != nil && !reader.marks.contains { $0.place == .unknown } }
    return reader
}

/// The UTF-16 range of `words` on a page, as a selection would give it.
@MainActor private func spans(_ words: String, page: Int = 0, in reader: PDFReader) throws -> [PageSpan] {
    let text = try #require(reader.document?.page(at: page)?.string) as NSString
    let range = text.range(of: words)
    try #require(range.location != NSNotFound, "\(words) in \(text)")
    return [PageSpan(page: page, range: range.location..<range.upperBound)]
}

/// Selects words and highlights them, as the toolbar does.
@MainActor @discardableResult
private func highlight(_ words: String, in reader: PDFReader, color: HighlightColor = .yellow, note: Bool = false) throws -> PDFReader.Mark.ID {
    reader.selection = try spans(words, in: reader)
    reader.highlightSelection(color, note: note)
    return try #require(reader.marks.last?.id)
}

@MainActor private func saved(_ reader: PDFReader) async throws {
    try await wait("saved") { !reader.isSaving }
}

@MainActor private func mark(_ id: PDFReader.Mark.ID, _ reader: PDFReader) throws -> PDFReader.Mark {
    try #require(reader.marks.first { $0.id == id })
}

@MainActor private func inWindow(_ view: NSView, size: CGSize = CGSize(width: 600, height: 800)) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    view.frame = NSRect(origin: .zero, size: size)
    window.contentView = view
    window.orderBack(nil)
    window.layoutIfNeeded()
    return window
}

private extension PDFReader.Mark {
    var spans: [PageSpan] { if case .at(let spans) = place { spans } else { [] } }
}

// MARK: Placing on real pages

@MainActor @Suite struct PDFPlacementTests {
    @Test func aSelectionComesBackToTheSameWords() async throws {
        let reader = try await open(PDFAPI(PreviewPDF.data(pages)))
        let view = MarkedPDFView(reader: reader)
        view.show(try #require(reader.document))
        let text = try #require(reader.text)
        let document = try #require(reader.document)
        let first = try #require(document.page(at: 0))
        let second = try #require(document.page(at: 1))
        let onFirst = try #require(first.string) as NSString
        // Within a line, over a line break, and over the page break.
        let selections = [
            document.selection(from: first, atCharacterIndex: onFirst.range(of: "quick").location,
                               to: first, atCharacterIndex: onFirst.range(of: "brown").upperBound - 1),
            document.selection(from: first, atCharacterIndex: onFirst.range(of: "one.").location,
                               to: first, atCharacterIndex: onFirst.range(of: "fox").upperBound - 1),
            document.selection(from: first, atCharacterIndex: onFirst.range(of: "very").location, to: second, atCharacterIndex: 10),
        ]
        for selection in selections {
            let selection = try #require(selection)
            view.setCurrentSelection(selection, animate: false)
            let chosen = view.selectedSpans
            let quote = try #require(text.quote(chosen))
            #expect(quote.text.split(whereSeparator: \.isWhitespace) == selection.string?.split(whereSeparator: \.isWhitespace))
            let kept = Highlight(id: "h", bookmarkId: "b3", startOffset: quote.startOffset, endOffset: quote.endOffset,
                                 text: quote.text, prefix: quote.prefix, suffix: quote.suffix)
            #expect(text.place(kept) == chosen, "\(quote.text)")
            // And with no offsets or context at all, as from another client.
            #expect(text.place(stored(quote.text)) == chosen, "\(quote.text)")
        }
        #expect(view.selectedSpans.map(\.page) == [0, 1])
    }

    @Test func marksSitOnTheirWords() async throws {
        let api = PDFAPI(PreviewPDF.data(pages), highlights: [
            stored("lazy dog and keeps", note: "n"),
            stored("end of this page and carries on", id: "h2", color: .blue),
            stored("never written", id: "h3"),
        ])
        let reader = try await open(api)
        #expect(reader.unplaced.map(\.id) == ["h3"])
        let view = MarkedPDFView(reader: reader)
        view.show(try #require(reader.document))
        view.update(reader.marks)
        func drawn(_ page: Int) throws -> [MarkAnnotation] {
            try #require(reader.document?.page(at: page)).annotations.compactMap { $0 as? MarkAnnotation }
        }
        #expect(try Set(drawn(0).map(\.markID)) == ["h1", "h2"])
        #expect(try drawn(1).map(\.markID) == ["h2"])
        for annotation in try drawn(0) + drawn(1) {
            let page = try #require(annotation.page)
            // The words under the middle of a line are the highlight's.
            let under = try #require(page.selection(for: annotation.line.insetBy(dx: 2, dy: annotation.line.height * 0.3))?.string)
            let quote = try #require(api.highlights.first { $0.id == annotation.markID }?.text)
            #expect(quote.contains(under.trimmingCharacters(in: .whitespacesAndNewlines)), "\(under) in \(quote)")
        }
        // Only what changed is replaced.
        let before = try drawn(0)
        reader.setColor(.red, of: "h1")
        view.update(reader.marks)
        #expect(try drawn(0).filter { $0.markID == "h2" }.allSatisfy { new in before.contains { $0 === new } })
        #expect(try drawn(0).filter { $0.markID == "h1" }.allSatisfy { new in !before.contains { $0 === new } })
        reader.delete("h1")
        view.update(reader.marks)
        #expect(try drawn(0).map(\.markID).allSatisfy { $0 == "h2" })
    }

    /// The annotation draws where the words are, the text stays dark, and pending has no fill; also on a turned page.
    @Test(arguments: [0, 90]) func drawing(rotation: Int) async throws {
        let reader = try await open(PDFAPI(PreviewPDF.data(pages), highlights: [stored("lazy dog")]))
        let document = try #require(reader.document)
        let page = try #require(document.page(at: 0))
        page.rotation = rotation
        let view = MarkedPDFView(reader: reader)
        view.show(document)

        func colours(_ marks: [PDFReader.Mark]) throws -> (yellow: Int, dark: Int) {
            view.update(marks)
            let line = try #require(page.annotations.compactMap { $0 as? MarkAnnotation }.first).line
            let area = line.applying(page.transform(for: .mediaBox))
            let box = page.bounds(for: .mediaBox).applying(page.transform(for: .mediaBox))
            let context = try #require(CGContext(
                data: nil, width: Int(box.width), height: Int(box.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(.white)
            context.fill(CGRect(x: 0, y: 0, width: box.width, height: box.height))
            page.draw(with: .mediaBox, to: context)
            let image = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
            var yellow = 0, dark = 0
            for x in Int(area.minX)..<Int(area.maxX) {
                for y in Int(area.minY)..<Int(area.maxY) {
                    guard let colour = image.colorAt(x: x, y: Int(box.height) - 1 - y) else { continue }
                    if colour.redComponent > 0.9, colour.greenComponent > 0.8, colour.blueComponent < 0.65 { yellow += 1 }
                    if colour.redComponent < 0.35, colour.greenComponent < 0.35, colour.blueComponent < 0.35 { dark += 1 }
                }
            }
            return (yellow, dark)
        }

        let filled = try colours(reader.marks)
        #expect(filled.yellow > 100 && filled.dark > 20, "\(filled)")
        var pending = try #require(reader.marks.first)
        pending.stored = nil
        let outlined = try colours([pending])
        #expect(outlined.yellow == 0 && outlined.dark > 20, "\(outlined)")
    }

    @Test func clickingAMarkOpensItAndTheTopmostWins() async throws {
        let api = PDFAPI(PreviewPDF.data(pages), highlights: [
            stored("brown fox jumps over", id: "under"), stored("fox jumps", id: "over", note: "top"),
        ])
        let reader = try await open(api)
        let view = MarkedPDFView(reader: reader)
        let window = inWindow(view)
        defer { window.close() }
        view.show(try #require(reader.document))
        view.update(reader.marks)
        view.layoutDocumentView()
        let page = try #require(reader.document?.page(at: 0))
        func point(_ words: String) throws -> CGPoint {
            let range = (try #require(page.string) as NSString).range(of: words)
            let box = try #require(page.selection(for: range)).bounds(for: page)
            return view.convert(CGPoint(x: box.midX, y: box.midY), from: page)
        }
        view.click(at: try point("jumps"))
        #expect(reader.openID == "over" && reader.draft == "top" && reader.openBox != nil)
        view.click(at: try point("brown"))
        #expect(reader.openID == "under" && reader.draft.isEmpty)
        reader.closeNote(save: true)
        view.click(at: try point("Alpha"))
        #expect(reader.openID == nil)
        #expect(api.writes.isEmpty)
    }

    /// Showing the toolbar lays the view out again, which must not hide it.
    @Test func theToolbarSettlesAndStays() async throws {
        let reader = try await open(PDFAPI(PreviewPDF.data(pages)))
        let host = NSHostingView(rootView: PDFReaderView(reader: reader))
        host.sizingOptions = []
        let window = inWindow(host)
        defer { window.close() }
        func find(_ view: NSView) -> MarkedPDFView? { view as? MarkedPDFView ?? view.subviews.lazy.compactMap(find).first }
        try await wait("view") { find(host)?.document != nil }
        let view = try #require(find(host))
        let page = try #require(view.document?.page(at: 0))
        view.setCurrentSelection(page.selection(for: NSRange(location: 0, length: 5)), animate: false)
        try await wait("toolbar") { reader.selectionBox != nil }
        // Watched for a while: there is nothing to wait for when nothing should happen.
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(20))
            try #require(reader.selectionBox != nil)
        }
        // What floats over the pages leaves the rest of them to the mouse.
        for point in [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 400), CGPoint(x: 500, y: 700)] {
            #expect(host.hitTest(point)?.isDescendant(of: view) == true, "\(point)")
        }
        reader.highlightSelection()
        #expect(reader.selectionBox == nil)
        try await wait("cleared") { view.currentSelection == nil }

        // Nor may the note's popover close by itself.
        let id = try #require(reader.marks.first?.id)
        reader.openNote(id)
        try await wait("popover") { reader.openBox != nil }
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(20))
            try #require(reader.openID == id)
        }
        #expect(window.childWindows?.isEmpty == false || NSApp.windows.contains { $0.className.contains("Popover") })
        reader.closeNote(save: false)
    }

    /// Events given to the view under the pointer: PDFKit has views of its own there, which could keep them to themselves.
    @Test func theMouseReachesTheMarks() async throws {
        let reader = try await open(PDFAPI(PreviewPDF.data(pages), highlights: [stored("brown fox", id: "a")]))
        let view = MarkedPDFView(reader: reader)
        let window = inWindow(view)
        defer { window.close() }
        view.show(try #require(reader.document))
        view.update(reader.marks)
        view.layoutDocumentView()
        let page = try #require(reader.document?.page(at: 0))
        let range = (try #require(page.string) as NSString).range(of: "brown")
        let box = try #require(page.selection(for: range)).bounds(for: page)
        let point = view.convert(view.convert(CGPoint(x: box.midX, y: box.midY), from: page), to: nil)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        // Waiting in the queue, in case the press is followed by a loop of PDFKit's own.
        // Straight to the view hit, one of PDFKit's: a test's window is never key, so `sendEvent` would only try to make it so.
        let target = try #require(window.contentView?.superview?.hitTest(point))
        #expect(target !== view && target.isDescendant(of: view))
        // `PDFView` follows the press in a loop of its own and takes the release from the queue, so that goes in first.
        let down = try event(.leftMouseDown)
        NSApp.postEvent(try event(.leftMouseUp), atStart: true)
        target.mouseDown(with: down)
        try await wait("opened") { reader.openID == "a" }
    }

    /// The keys, given to the real popover as AppKit would: Escape discards, ⌘↩ saves.
    @Test func escapeDiscardsAndCommandReturnSaves() async throws {
        let api = PDFAPI(PreviewPDF.data(pages), highlights: [stored("brown fox", id: "a", note: "old")])
        let reader = try await open(api)
        let host = NSHostingView(rootView: PDFReaderView(reader: reader))
        host.sizingOptions = []
        let window = inWindow(host)
        defer { window.close() }

        func press(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) async throws {
            reader.openNote("a")
            var popover: NSWindow?
            try await wait("popover") {
                popover = window.childWindows?.first { $0.isVisible }
                return popover != nil
            }
            reader.draft = "typed \(code)"
            let target = try #require(popover)
            try await wait("key handled") {
                let event = try #require(NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: target.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
                return target.performKeyEquivalent(with: event)
            }
            try await wait("closed") { reader.openID == nil && !(window.childWindows ?? []).contains { $0.isVisible } }
            try await saved(reader)
        }

        try await press("\u{1b}", code: 53)
        #expect(api.writes.isEmpty)
        try await press("\r", code: 36, .command)
        #expect(api.writes == [.update("a", HighlightChange(note: "typed 36"))])
    }

    @Test func theMenuOffersTheActionsForASelection() async throws {
        let reader = try await open(PDFAPI(PreviewPDF.data(pages)))
        let view = MarkedPDFView(reader: reader)
        view.show(try #require(reader.document))
        let menu = NSMenu()
        view.addHighlightItems(to: menu)
        #expect(menu.items.isEmpty)
        let page = try #require(reader.document?.page(at: 0))
        view.setCurrentSelection(page.selection(for: NSRange(location: 0, length: 5)), animate: false)
        view.addHighlightItems(to: menu)
        #expect(menu.items.prefix(2).map(\.title) == ["Highlight", "Add Note"])
        #expect(menu.items.first?.submenu?.items.map(\.title) == ["Yellow", "Red", "Green", "Blue"])
    }

    @Test(arguments: [
        // Above, centred.
        (CGRect(x: 200, y: 300, width: 100, height: 20), CGPoint(x: 150, y: 252)),
        // No room above the toolbar: below.
        (CGRect(x: 200, y: 60, width: 100, height: 20), CGPoint(x: 150, y: 88)),
        // Never off the sides.
        (CGRect(x: 0, y: 300, width: 20, height: 20), CGPoint(x: 8, y: 252)),
        (CGRect(x: 580, y: 300, width: 20, height: 20), CGPoint(x: 392, y: 252)),
        // A selection taller than the pane: still on screen.
        (CGRect(x: 200, y: 20, width: 100, height: 900), CGPoint(x: 150, y: 752)),
    ]) func theToolbarStaysInThePane(selection: CGRect, origin: CGPoint) {
        let size = CGSize(width: 200, height: 40)
        #expect(BesideSelection.origin(of: size, selection: selection, in: CGSize(width: 600, height: 800), topInset: 52) == origin)
    }
}

// MARK: The reader

@MainActor @Suite struct PDFReaderTests {
    @Test func highlightingSavesTheQuoteAndColour() async throws {
        let api = PDFAPI(PreviewPDF.data(pages))
        let reader = try await open(api)
        api.hold()
        let id = try highlight("lazy dog", in: reader, color: .green)
        // On screen at once, as pending.
        #expect(try mark(id, reader).isPending)
        #expect(reader.selection.isEmpty && reader.selectionsUsed == 1 && reader.hasUnsaved)
        api.release()
        try await saved(reader)
        let new = try #require(api.highlights.first)
        #expect(new.text == "lazy dog" && new.color == .green && new.note == nil && new.endOffset - new.startOffset == 8)
        #expect(new.prefix?.hasSuffix("over the ") == true && new.suffix?.hasPrefix(" and keeps") == true)
        #expect(try !mark(id, reader).isPending)
        #expect(!reader.hasUnsaved)
        // The same words again only recolour it.
        try highlight("lazy dog", in: reader, color: .red)
        try await saved(reader)
        #expect(api.writes.count == 2 && api.writes.last == .update("new1", HighlightChange(color: .red)))
    }

    @Test func aHighlightMadeBeforeTheTextIsReadWaitsForIt() async throws {
        let long = Array(repeating: PreviewPDF.pages[0], count: 150)
        let api = PDFAPI(PreviewPDF.data(long))
        let reader = PDFReader(file: file, library: Library(client: api))
        reader.load()
        try await wait("file") { reader.phase == .ready }
        #expect(reader.text == nil)
        let id = try highlight("Grain runs", in: reader)
        #expect(try mark(id, reader).isPending)
        try await saved(reader)
        #expect(api.highlights.map(\.text) == ["Grain runs"])
    }

    @Test func changesMadeWhileItIsBeingSavedFollow() async throws {
        let api = PDFAPI(PreviewPDF.data(pages))
        let reader = try await open(api)
        api.hold()
        let id = try highlight("lazy dog", in: reader)
        try await wait("posted") { api.writes.count == 1 }
        reader.setColor(.blue, of: id)
        reader.setNote("later", of: id)
        api.release()
        try await saved(reader)
        #expect(api.writes.last == .update("new1", HighlightChange(color: .blue, note: "later")))
        #expect(api.writes.count == 2 && !reader.hasUnsaved)
    }

    @Test func deletingWhileItIsBeingSavedDeletesItAfter() async throws {
        let api = PDFAPI(PreviewPDF.data(pages))
        let reader = try await open(api)
        api.hold()
        let id = try highlight("lazy dog", in: reader)
        try await wait("posted") { api.writes.count == 1 }
        reader.delete(id)
        reader.delete(id)
        #expect(reader.marks.isEmpty)
        api.release()
        try await saved(reader)
        #expect(api.writes.last == .delete("new1") && api.writes.count == 2)
        #expect(api.highlights.isEmpty && !reader.hasUnsaved)
    }

    @Test func aFailedSaveCanBeTriedAgain() async throws {
        let api = PDFAPI(PreviewPDF.data(pages))
        let reader = try await open(api)
        api.fail(.server(status: 500))
        let id = try highlight("lazy dog", in: reader, note: true)
        reader.draft = "typed"
        reader.closeNote(save: true)
        try await saved(reader)
        #expect(try mark(id, reader).failure == .create(.server(status: 500)))
        #expect(try mark(id, reader).note == "typed")
        #expect(reader.failed.map(\.id) == [id])
        api.fail(nil)
        reader.retry(id)
        reader.retry(id)
        try await saved(reader)
        #expect(api.highlights.map(\.note) == ["typed"])
        #expect(try mark(id, reader).failure == nil && !mark(id, reader).isPending)
    }

    @Test func aLostReplyIsAdoptedNotPostedTwice() async throws {
        let api = PDFAPI(PreviewPDF.data(pages))
        let reader = try await open(api)
        api.loseReplies(true)
        let id = try highlight("lazy dog", in: reader)
        try await saved(reader)
        #expect(try mark(id, reader).failure == .create(.unreachable))
        reader.setNote("added since", of: id)
        try await saved(reader)
        api.loseReplies(false)
        reader.retry(id)
        try await saved(reader)
        #expect(api.highlights.count == 1 && api.highlights.first?.note == "added since")
        #expect(api.writes.filter { if case .create = $0 { true } else { false } }.count == 1)
        #expect(!reader.hasUnsaved)
    }

    @Test func discardingAnUnsavedHighlightRemovesIt() async throws {
        let api = PDFAPI(PreviewPDF.data(pages))
        let reader = try await open(api)
        api.fail(.unreachable)
        let id = try highlight("lazy dog", in: reader)
        try await saved(reader)
        reader.discard(id)
        #expect(reader.marks.isEmpty && !reader.hasUnsaved)
    }

    @Test func notesAreSavedClearedAndDiscarded() async throws {
        let api = PDFAPI(PreviewPDF.data(pages), highlights: [stored("lazy dog")])
        let reader = try await open(api)
        reader.openNote("h1")
        reader.draft = "Why lazy?"
        reader.saveNote()
        #expect(reader.openID == nil)
        try await saved(reader)
        #expect(api.highlights.first?.note == "Why lazy?")
        // Escape.
        reader.openNote("h1")
        reader.draft = "never mind"
        reader.closeNote(save: false)
        // Unchanged: nothing to send.
        reader.openNote("h1")
        reader.closeNote(save: true)
        // Emptied by clicking away.
        reader.openNote("h1")
        reader.draft = "  \n "
        reader.closeNote(save: true)
        try await saved(reader)
        #expect(api.writes == [.update("h1", HighlightChange(note: "Why lazy?")),
                               .update("h1", HighlightChange(note: .some(nil)))])
        #expect(try mark("h1", reader).note == nil)
    }

    @Test func aFailedNoteShowsTheServersAndKeepsTheTypedText() async throws {
        let api = PDFAPI(PreviewPDF.data(pages), highlights: [stored("lazy dog", note: "old")])
        let reader = try await open(api)
        api.fail(.unreachable)
        reader.openNote("h1")
        reader.draft = "new and long"
        reader.saveNote()
        try await saved(reader)
        #expect(try mark("h1", reader).note == "old")
        #expect(try mark("h1", reader).failure == .edit(HighlightChange(note: "new and long"), .unreachable))
        // A colour saved meanwhile doesn't lose it.
        api.fail(nil)
        reader.setColor(.blue, of: "h1")
        try await saved(reader)
        #expect(try mark("h1", reader).failure != nil && mark("h1", reader).color == .blue)
        reader.openNote("h1")
        #expect(reader.draft == "new and long")
        reader.closeNote(save: false)
        reader.retry("h1")
        try await saved(reader)
        #expect(api.highlights.first?.note == "new and long")
        #expect(try mark("h1", reader).failure == nil && mark("h1", reader).note == "new and long")
    }

    @Test func deleteAndAFailedDelete() async throws {
        let api = PDFAPI(PreviewPDF.data(pages), highlights: [stored("lazy dog")])
        let reader = try await open(api)
        api.fail(.server(status: 500))
        reader.openNote("h1")
        reader.delete("h1")
        #expect(reader.marks.isEmpty && reader.openID == nil)
        try await saved(reader)
        #expect(try mark("h1", reader).failure == .delete(.server(status: 500)))
        api.fail(nil)
        reader.retry("h1")
        try await saved(reader)
        #expect(reader.marks.isEmpty && api.highlights.isEmpty && !reader.hasUnsaved)
    }

    @Test func leavingDoesNotCancelASave() async throws {
        let api = PDFAPI(PreviewPDF.data(pages))
        let library = Library(client: api)
        let shelf = PDFShelf()
        var reader: PDFReader? = shelf.reader(for: file, library: library)
        reader?.load()
        try await wait("load") { reader?.text != nil }
        api.hold()
        try highlight("lazy dog", in: try #require(reader), note: true)
        reader?.draft = "typed on the way out"
        shelf.leave(try #require(reader))
        #expect(shelf.readers.count == 1)
        reader = nil
        api.release()
        try await wait("saved") { api.highlights.first?.note == "typed on the way out" }
    }

    @Test func aFailureAfterLeavingIsStillThereOnReturn() async throws {
        let api = PDFAPI(PreviewPDF.data(pages), highlights: [stored("lazy dog")])
        let library = Library(client: api)
        let shelf = PDFShelf()
        let reader = shelf.reader(for: file, library: library)
        reader.load()
        try await wait("load") { reader.text != nil && !reader.marks.isEmpty }
        api.fail(.unreachable)
        reader.openNote("h1")
        reader.draft = "do not lose me"
        shelf.leave(reader)
        #expect(reader.document == nil)
        try await saved(reader)
        let again = shelf.reader(for: file, library: library)
        #expect(again === reader)
        again.load()
        try await wait("load") { again.phase == .ready }
        again.openNote("h1")
        #expect(again.draft == "do not lose me")
        again.closeNote(save: false)
        again.discard("h1")
        shelf.leave(again)
        #expect(shelf.readers.isEmpty)
    }

    @Test func filesThatCannotBeRead() async throws {
        let api = PDFAPI()
        let reader = PDFReader(file: file, library: Library(client: api))
        for (served, phase) in [(Result<Data, KarakeepError>.failure(.tooLarge), PDFReader.Phase.failed(.tooLarge)),
                                (.success(Data("not a PDF".utf8)), .unreadable),
                                (.success(try locked()), .locked)] {
            api.serve(served)
            reader.load()
            try await wait("\(phase)") { reader.phase == phase }
        }
        api.serve(.success(PreviewPDF.data(pages)))
        reader.load()
        try await wait("ready") { reader.phase == .ready }
    }

    @Test func aPDFWithoutTextCannotBeHighlighted() async throws {
        let reader = try await open(PDFAPI(PreviewPDF.data([""]), highlights: [stored("x")]))
        #expect(reader.hasNoText && reader.unplaced.count == 1)
        reader.selection = [PageSpan(page: 0, range: 0..<1)]
        reader.highlightSelection()
        #expect(reader.marks.count == 1 && reader.selectionsUsed == 0)
    }

    private func locked() throws -> Data {
        let document = try #require(PDFDocument(data: PreviewPDF.data(pages)))
        return try #require(document.dataRepresentation(options: [PDFDocumentWriteOption.userPasswordOption: "secret",
                                                                  PDFDocumentWriteOption.ownerPasswordOption: "owner"]))
    }
}

// MARK: The tab

@MainActor @Suite struct PDFTabTests {
    @Test func onlyWebLinksAndPDFsHaveASecondTab() {
        for bookmark in PreviewBookmarks.all {
            let reading = Reading(bookmark)
            switch bookmark.kind {
            case .pdf: #expect(reading == .pdf(PDFFile(bookmarkID: "b3", assetID: "a1")))
            case .link, .article: #expect(reading != nil)
            case .image, .file, .note: #expect(reading == nil, "\(bookmark.id)")
            }
        }
        #expect(DetailTab.web.title(for: .pdf) == "PDF" && DetailTab.web.title(for: .article) == "Web")
        #expect(DetailTab.details.title(for: .pdf) == "Details")
        #expect(DetailTab.allCases.map(\.rawValue) == ["details", "web"])
    }

    /// Details asks for nothing; the file is fetched once and kept until another bookmark is chosen.
    @Test func theFileIsFetchedWhenChosenAndKept() async throws {
        let api = PDFAPI()
        let library = Library(client: api)
        await library.load()
        let defaults = UserDefaults(suiteName: "karakeep.tests.pdf")!
        defaults.removePersistentDomain(forName: "karakeep.tests.pdf")
        let host = NSHostingView(rootView: DetailView(library: library).defaultAppStorage(defaults))
        host.sizingOptions = []
        let window = inWindow(host, size: CGSize(width: 700, height: 700))
        defer { window.close() }
        func pdfView(_ view: NSView) -> MarkedPDFView? {
            view as? MarkedPDFView ?? view.subviews.lazy.compactMap(pdfView).first
        }

        library.selectedBookmarkID = PreviewBookmarks.pdf.id
        try await wait("shown") { host.layoutSubtreeIfNeeded(); return true }
        #expect(api.calls.isEmpty)
        defaults.set(DetailTab.web.rawValue, forKey: DetailTab.storageKey)
        try await wait("pdf") { pdfView(host)?.document != nil }
        let first = try #require(pdfView(host))
        defaults.set(DetailTab.details.rawValue, forKey: DetailTab.storageKey)
        try await wait("details") { host.layoutSubtreeIfNeeded(); return true }
        defaults.set(DetailTab.web.rawValue, forKey: DetailTab.storageKey)
        try await wait("back") { pdfView(host) === first }
        #expect(api.calls.filter { $0 == .file }.count == 1)
        library.selectedBookmarkID = PreviewBookmarks.note.id
        try await wait("gone") { pdfView(host) == nil }
    }
}
