import AppKit
import KarakeepKit
import PDFKit
import SwiftUI
import Testing
@testable import Karakeep

// MARK: On real pages

/// The tab in a window behind everything, which never takes the keyboard.
@MainActor private struct Tab {
    let api: PDFAPI
    let reader: PDFReader
    let view: MarkedPDFView
    let window: NSWindow

    init(_ highlights: [Highlight], pages: [String] = PreviewPDF.pages, width: CGFloat = 1100, height: CGFloat = 700,
         beside: Bool = true) async throws {
        api = PDFAPI(PreviewPDF.data(pages), highlights: highlights)
        reader = try await open(api)
        let host = NSHostingView(rootView: PDFReaderView(reader: reader, notesBeside: .constant(beside)))
        host.sizingOptions = []
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.setContentSize(NSSize(width: width, height: height))
        window.orderBack(nil)
        func find(_ view: NSView) -> MarkedPDFView? { view as? MarkedPDFView ?? view.subviews.lazy.compactMap(find).first }
        try await wait("view") { find(host)?.document != nil }
        view = try #require(find(host))
        let noted = highlights.filter { $0.note != nil }.count
        try await wait("notes") { [view] in view.notes.arranged.count >= min(noted, 1) }
        try await Task.sleep(for: .milliseconds(100))
    }

    /// A mark's note as it is on screen.
    func note(_ id: PDFReader.Mark.ID) throws -> NoteView {
        try #require(view.notes.arranged.first { $0.key.id == id }, "no note for \(id)")
    }

    var editor: NSTextView? {
        func find(_ view: NSView) -> NSTextView? { view as? NSTextView ?? view.subviews.lazy.compactMap(find).first }
        return find(view.notes)
    }

    var pdfPage: PDFPage { get throws { try #require(view.document?.page(at: 0)) } }

    /// Where words are, as the notes count: from the top left of the view.
    func box(_ words: String) throws -> CGRect {
        let page = try pdfPage
        let range = (try #require(page.string) as NSString).range(of: words)
        try #require(range.location != NSNotFound, "\(words)")
        let box = view.convert(try #require(page.selection(for: range)).bounds(for: page), from: page)
        return CGRect(x: box.minX, y: view.bounds.height - box.maxY, width: box.width, height: box.height)
    }

    var pageBox: CGRect {
        get throws {
            let box = view.convert(try pdfPage.bounds(for: .cropBox), from: try pdfPage)
            return CGRect(x: box.minX, y: view.bounds.height - box.maxY, width: box.width, height: box.height)
        }
    }

    /// The last word of the first line that reaches the right margin.
    func lineEnd() throws -> String {
        let page = try pdfPage
        let all = try #require(page.selection(for: NSRange(location: 0, length: page.numberOfCharacters)))
        let line = try #require(all.selectionsByLine().first { $0.bounds(for: page).maxX > 380 })
        return try #require(line.string?.split(whereSeparator: \.isWhitespace).suffix(2).joined(separator: " "))
    }

    func press(_ view: NSView) throws {
        view.mouseDown(with: try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: view.convert(CGPoint(x: 5, y: 5), to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    }

    func key(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) async throws {
        try await wait("key handled") {
            window.performKeyEquivalent(with: try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)))
        }
    }

    func settle() async throws { try await Task.sleep(for: .milliseconds(200)) }
}

@MainActor private func noted(_ text: String, _ id: String, _ note: String? = "A note") -> Highlight {
    Highlight(id: id, bookmarkId: "b3", startOffset: 0, endOffset: 0, text: text, note: note)
}

/// Dots on the pages, as notes are unless asked for beside them.
@MainActor @Suite(.serialized) struct PDFDotTests {
    @Test func aNoteNeverMovesThePage() async throws {
        let tab = try await Tab([], beside: false)
        defer { tab.window.close() }
        let before = try tab.pageBox, scale = tab.view.scaleFactor
        let page = try tab.pdfPage
        tab.view.setCurrentSelection(page.selection(for: (try #require(page.string) as NSString).range(of: "Paper is made")), animate: false)
        tab.reader.selection = tab.view.selectedSpans
        tab.reader.highlightSelection(note: true)
        try await wait("typing") { tab.editor != nil && tab.window.firstResponder === tab.editor }
        #expect(try tab.pageBox == before)
        tab.reader.draft = "Rags, once."
        tab.reader.saveNote()
        try await wait("saved") { tab.api.highlights.first?.note == "Rags, once." }
        try await tab.settle()
        #expect(try tab.pageBox == before && tab.view.scaleFactor == scale)
        #expect(tab.view.notes.overlay.shown == nil && tab.view.notes.arranged.map(\.key.kind) == [.dot])
        // At the upper corner where the words end.
        let words = try tab.box("Paper is made"), id = try #require(tab.reader.marks.first?.id)
        let dot = try tab.note(id).frame
        #expect(abs(dot.midX - words.maxX - 2) < 1.5 && abs(dot.midY - words.minY + 1) < 1.5, "\(dot) \(words)")
    }

    @Test func pointingShowsTheNoteAndAClickOpensIt() async throws {
        let tab = try await Tab([noted("Paper is made", "a", "Why"), noted("Office paper", "bare", nil)], beside: false)
        defer { tab.window.close() }
        func move(to words: String) throws {
            let box = try tab.box(words)
            tab.view.mouseMoved(with: try #require(NSEvent.mouseEvent(
                with: .mouseMoved, location: tab.view.convert(CGPoint(x: box.midX, y: tab.view.bounds.height - box.midY), to: nil),
                modifierFlags: [], timestamp: 0, windowNumber: tab.window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 0, pressure: 0)))
        }
        let overlay = tab.view.notes.overlay
        try move(to: "Paper is made")
        try await wait("shown") { overlay.shown?.note == "Why" }
        let made = try tab.box("Paper is made")
        #expect(tab.reader.openID == nil && !overlay.frame.intersects(made))
        #expect(tab.view.bounds.contains(overlay.frame))
        // Onto the note in time keeps it; off it doesn't.
        try move(to: "Weight is")
        overlay.pointedAt(true)
        try await Task.sleep(for: .milliseconds(500))
        #expect(overlay.shown != nil)
        overlay.pointedAt(false)
        try await wait("gone") { overlay.shown == nil }
        try move(to: "Office paper")
        try await Task.sleep(for: .milliseconds(400))
        #expect(overlay.shown == nil)
        // The dot, found by the mouse, shows it and opens it.
        let dot = try tab.note("a")
        let middle = tab.view.notes.convert(CGPoint(x: dot.frame.midX, y: dot.frame.midY), to: tab.view.superview)
        #expect(tab.view.hitTest(middle) === dot)
        dot.hover(true)
        try await wait("shown by its dot") { overlay.shown?.isOpen == false && dot.shown?.isStrong == true }
        try tab.press(dot)
        try await wait("editor") { overlay.shown?.isOpen == true && tab.editor?.string == "Why" }
        // Another's words: this is saved, that opens.
        tab.reader.draft = "Why not"
        let office = try tab.box("Office paper")
        tab.view.click(at: CGPoint(x: office.midX, y: tab.view.bounds.height - office.midY))
        try await wait("next") { overlay.shown?.id == "bare" && tab.api.highlights.first { $0.id == "a" }?.note == "Why not" }
        #expect(tab.view.notes.arranged.map(\.key.id) == ["a"])
    }

    @Test func dotsAndTheNoteStayWithTheirWords() async throws {
        let tab = try await Tab([noted("Weight is", "a")], beside: false)
        defer { tab.window.close() }
        tab.reader.openNote("a")
        try await wait("open") { tab.editor != nil }
        let overlay = tab.view.notes.overlay
        func check(_ what: String) throws {
            let words = try tab.box("Weight is"), dot = try tab.note("a").frame
            #expect(abs(dot.midX - words.maxX - 2) < 1.5 && abs(dot.midY - words.minY + 1) < 1.5, "\(what)")
            #expect(min(abs(overlay.frame.minY - words.maxY - 8), abs(words.minY - 8 - overlay.frame.maxY)) < 1.5, "\(what)")
        }
        try check("first")
        let clip = try #require(tab.view.documentView?.enclosingScrollView?.contentView)
        clip.scroll(to: CGPoint(x: clip.bounds.origin.x, y: clip.bounds.origin.y + 60))
        // At once, with no turn of the run loop in between.
        try check("scrolled")
        tab.view.scaleFactor *= 1.3
        try await tab.settle()
        try check("zoomed")
        #expect(tab.reader.openID == "a")
        // On a page turned on its side the dot is still at the upper right of the words as they are shown.
        try tab.pdfPage.rotation = 90
        tab.view.layoutDocumentView()
        tab.view.arrangeNotes()
        try check("turned")
    }

    @Test(arguments: [360.0, 700]) func theNoteStaysInThePane(width: Double) async throws {
        let tab = try await Tab([noted("A field guide", "a"), noted("Weight is", "b")], width: width, beside: false)
        defer { tab.window.close() }
        for id in ["a", "b"] {
            tab.reader.openNote(id)
            try await wait("open") { tab.view.notes.overlay.shown?.id == id }
            try await tab.settle()
            #expect(tab.view.bounds.contains(tab.view.notes.overlay.frame), "\(id) \(tab.view.notes.overlay.frame)")
        }
    }

    /// The switch, with the view as it is: cards and room for them, then dots and the page as before.
    @Test func notesCanBePutBesideThePageAndBack() async throws {
        let tab = try await Tab([noted("A field guide", "a")], width: 1100, beside: false)
        defer { tab.window.close() }
        let before = try tab.pageBox
        tab.view.scaleFactor *= 1.5
        try await tab.settle()
        tab.view.notesBeside = true
        try await tab.settle()
        #expect(tab.view.notes.arranged.map(\.key.kind) == [.card])
        #expect(try tab.pageBox.minX > 220 && tab.view.notes.overlay.shown == nil)
        tab.view.notesBeside = false
        try await tab.settle()
        #expect(tab.view.notes.arranged.map(\.key.kind) == [.dot])
        let after = try tab.pageBox
        #expect(abs(after.width - before.width) < 1)
        let press = try #require(NSEvent.mouseEvent(
            with: .rightMouseDown, location: tab.view.convert(CGPoint(x: 300, y: 300), to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: tab.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try #require(tab.view.menu(for: press))
        #expect(menu.items.last?.title == "Notes Beside the Page" && menu.items.last?.state == .off)
    }
}

/// Cards beside the pages.
@MainActor @Suite(.serialized) struct PDFNoteTests {
    @Test func eachNoteSitsOnTheNearerSide() async throws {
        let probe = try await Tab([])
        let end = try probe.lineEnd()
        probe.window.close()
        let tab = try await Tab([noted("A field guide", "left"), noted(end, "right")], width: 1400)
        defer { tab.window.close() }
        let pdf = tab.view
        let page = try tab.pageBox
        let left = try tab.note("left"), right = try tab.note("right")
        #expect(left.key.kind == .card && right.key.kind == .card)
        #expect(left.frame.maxX <= page.minX - 15, "\(left.frame) \(page)")
        #expect(right.frame.minX >= page.maxX + 15, "\(right.frame) \(page)")
        // Both are wholly in view, and level with their words.
        #expect(tab.view.bounds.contains(left.frame) && tab.view.bounds.contains(right.frame))
        #expect(abs(left.frame.minY + 14 - (try tab.box("A field guide").maxY + 1)) < 2)
        #expect(left.accessibilityLabel() == "Note on 'A field guide'" && left.accessibilityValue() as? String == "A note")
        #expect(left.accessibilityRole() == .button)
        // Tab goes down the page, not side by side.
        #expect(left.nextKeyView === right)
        func press(tabOn responder: NSResponder) throws {
            responder.keyDown(with: try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)))
        }
        // From the pages, then on down.
        let pages = try #require(pdf.documentView)
        #expect(pdf.window?.makeFirstResponder(pages) == true)
        try press(tabOn: pages)
        #expect(pdf.window?.firstResponder === left)
        try press(tabOn: left)
        #expect(pdf.window?.firstResponder === right)
    }

    @Test func roomIsKeptOnlyOnTheSidesWithNotes() async throws {
        let tab = try await Tab([noted("A field guide", "left")])
        defer { tab.window.close() }
        let page = try tab.pageBox
        #expect(page.minX > 220 && tab.view.bounds.width - page.maxX < 8, "\(page) \(tab.view.bounds)")
        let bare = try await Tab([])
        defer { bare.window.close() }
        #expect(try bare.pageBox.minX < 12)
    }

    @Test func crowdedCardsStackInReadingOrder() async throws {
        let long = String(repeating: "A long note that goes on. ", count: 12)
        let tab = try await Tab([noted("Paper is made", "a", long), noted("of fibres", "b", long),
                                 noted("Grain runs", "c", long)],
                                width: 1400)
        defer { tab.window.close() }
        let cards = tab.view.notes.arranged
        #expect(cards.map(\.key.id) == ["a", "b", "c"])
        let columns = Dictionary(grouping: cards) { $0.frame.minX }
        for column in columns.values {
            for (above, below) in zip(column, column.dropFirst()) {
                #expect(below.frame.minY >= above.frame.maxY + 7, "\(above.frame) \(below.frame)")
            }
        }
        // Four lines and an ellipsis.
        #expect(cards.allSatisfy { $0.frame.height < 100 })
        // Chosen: all of it, level with its mark.
        tab.reader.openNote("c")
        try await tab.settle()
        let chosen = try tab.note("c")
        #expect(chosen.key.kind == .editor && chosen.frame.height > 150)
        #expect(abs(chosen.frame.minY + 14 - (try tab.box("Grain runs").maxY + 1)) < 2)
        for other in tab.view.notes.arranged where other !== chosen && other.frame.minX == chosen.frame.minX {
            #expect(!other.frame.intersects(chosen.frame))
        }
    }

    @Test func aNarrowPaneHasMarkersThatOpenOverThePage() async throws {
        let tab = try await Tab([noted("A field guide", "a")], width: 420)
        defer { tab.window.close() }
        let marker = try tab.note("a")
        #expect(marker.key.kind == .marker && marker.frame.size == NoteGeometry.marker)
        #expect(marker.frame.maxX <= (try tab.box("A field guide").minX))
        #expect(try tab.pageBox.width > 360)
        try tab.press(marker)
        #expect(tab.reader.openID == "a")
        try await wait("editor") { tab.editor != nil }
        try await tab.settle()
        let editor = try tab.note("a")
        #expect(editor.key.kind == .editor && editor.frame.width == 240)
        #expect(tab.view.bounds.contains(editor.frame), "\(editor.frame) \(tab.view.bounds)")
        tab.reader.closeNote(save: false)
        try await wait("gone") { tab.editor == nil }
    }

    @Test func cardsAndHighlightsOpenTheEditorAndOneSavesTheOther() async throws {
        let tab = try await Tab([noted("Paper is made", "a", "one"), noted("Office paper", "b", "two")], width: 1400)
        defer { tab.window.close() }
        // From the card, as the mouse finds it.
        let card = try tab.note("a")
        let middle = tab.view.notes.convert(CGPoint(x: card.frame.midX, y: card.frame.midY), to: tab.view.superview)
        #expect(tab.view.hitTest(middle) === card)
        try tab.press(card)
        try await wait("typing") { tab.editor?.string == "one" && tab.window.firstResponder === tab.editor }
        tab.editor?.insertText(" more", replacementRange: NSRange(location: 3, length: 0))
        try await wait("draft") { tab.reader.draft == "one more" }
        // Straight to another card.
        try tab.press(tab.note("b"))
        try await wait("saved") { tab.api.writes == [.update("a", HighlightChange(note: "one more"))] }
        try await wait("second") { tab.editor?.string == "two" }
        try await tab.settle()
        #expect(tab.reader.openID == "b" && tab.reader.draft == "two")
        #expect(try tab.note("a").key.kind == .card)
        #expect(try tab.note("a").accessibilityValue() as? String == "one more")
        tab.reader.closeNote(save: true)
        try await tab.settle()
        // From the highlight.
        let words = try tab.box("Paper is made")
        tab.view.click(at: CGPoint(x: words.midX, y: tab.view.bounds.height - words.midY))
        try await wait("from the mark") { tab.editor?.string == "one more" }
        // Pointing at a mark picks out its line.
        tab.reader.closeNote(save: true)
        try await tab.settle()
        let office = try tab.box("Office paper")
        tab.view.mouseMoved(with: try #require(NSEvent.mouseEvent(
            with: .mouseMoved, location: tab.view.convert(CGPoint(x: office.midX, y: tab.view.bounds.height - office.midY), to: nil),
            modifierFlags: [], timestamp: 0, windowNumber: tab.window.windowNumber, context: nil, eventNumber: 0,
            clickCount: 0, pressure: 0)))
        #expect(tab.view.notes.hovered == "b")
        // By the keyboard's and VoiceOver's press.
        tab.reader.closeNote(save: true)
        try await tab.settle()
        #expect(try tab.note("b").accessibilityPerformPress())
        #expect(tab.reader.openID == "b")
    }

    @Test func escapeDiscardsAndCommandReturnSaves() async throws {
        let tab = try await Tab([noted("Paper is made", "a", "old")])
        defer { tab.window.close() }
        func type(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) async throws {
            tab.reader.openNote("a")
            try await wait("editor") { tab.editor != nil }
            tab.reader.draft = "typed \(code)"
            try await tab.settle()
            try await tab.key(characters, code: code, modifiers)
            try await wait("closed") { tab.reader.openID == nil && tab.editor == nil }
            try await wait("saved") { !tab.reader.isSaving }
        }
        try await type("\u{1b}", code: 53)
        #expect(tab.api.writes.isEmpty)
        try await type("\r", code: 36, .command)
        #expect(tab.api.writes == [.update("a", HighlightChange(note: "typed 36"))])
    }

    @Test func aPressElsewhereSavesAndAnEmptyCardGoes() async throws {
        let tab = try await Tab([noted("Paper is made", "a", nil)])
        defer { tab.window.close() }
        #expect(tab.view.notes.arranged.isEmpty)
        tab.reader.openNote("a")
        try await wait("card") { tab.editor != nil }
        tab.reader.closeNote(save: true)
        try await wait("gone") { tab.view.notes.arranged.isEmpty }
        #expect(tab.api.writes.isEmpty && tab.reader.marks.count == 1)

        tab.reader.openNote("a")
        try await wait("again") { tab.editor != nil }
        tab.reader.draft = "kept"
        // Outside the pages, under them.
        let outside = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: CGPoint(x: -5, y: -5), modifierFlags: [], timestamp: 0,
            windowNumber: tab.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        tab.view.pressed(outside)
        #expect(tab.reader.openID == "a", "nothing there to press")
        let button = NSButton(frame: NSRect(x: 0, y: 0, width: 40, height: 20))
        tab.window.contentView?.addSubview(button)
        let elsewhere = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: button.convert(CGPoint(x: 20, y: 10), to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: tab.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        tab.view.pressed(elsewhere)
        #expect(tab.reader.openID == nil)
        try await wait("saved") { tab.api.writes == [.update("a", HighlightChange(note: "kept"))] }
    }

    @Test func aNewNoteSurvivesBeingSavedUnderneath() async throws {
        let tab = try await Tab([])
        defer { tab.window.close() }
        tab.api.hold()
        let page = try tab.pdfPage
        let range = (try #require(page.string) as NSString).range(of: "Paper is made")
        tab.view.setCurrentSelection(page.selection(for: range), animate: false)
        tab.reader.selection = tab.view.selectedSpans
        let before = try tab.pageBox
        tab.reader.highlightSelection(note: true)
        try await wait("typing") { tab.editor != nil && tab.window.firstResponder === tab.editor }
        // The first note there is: no room is made for it until it is closed, so the page stays put.
        #expect(try tab.pageBox == before)
        let editor = try #require(tab.editor)
        editor.insertText("half", replacementRange: NSRange(location: 0, length: 0))
        try await wait("draft") { tab.reader.draft == "half" }
        tab.api.release()
        try await wait("made") { !tab.reader.isSaving }
        tab.reader.loadHighlights()
        try await tab.settle()
        #expect(tab.editor === editor && editor.string == "half" && tab.reader.openID != nil)
        #expect(try tab.pageBox == before)
        tab.reader.closeNote(save: true)
        try await tab.settle()
        // Now room is made, with the words where they were on the page.
        let after = try tab.pageBox
        #expect(after.width < before.width && abs(after.minY - before.minY) < 3, "before \(before) after \(after)")
        #expect(tab.view.notes.arranged.map(\.key.kind) == [.card])
    }

    @Test func aFailedNoteKeepsItsCard() async throws {
        let tab = try await Tab([noted("Paper is made", "a", nil)])
        defer { tab.window.close() }
        tab.api.fail(.unreachable)
        tab.reader.setNote("not there yet", of: "a")
        try await wait("failed") { !tab.reader.failed.isEmpty }
        try await tab.settle()
        let card = try tab.note("a")
        #expect(card.shown?.failed == true && card.accessibilityValue() as? String == "not there yet, not saved")
    }

    @Test func notesStayWithTheirWordsWhenScrolledAndZoomed() async throws {
        let tab = try await Tab([noted("Weight is", "a")])
        defer { tab.window.close() }
        func offset() throws -> CGFloat { try tab.note("a").frame.minY + 14 - (tab.box("Weight is").maxY + 1) }
        let clip = try #require(tab.view.documentView?.enclosingScrollView?.contentView)
        let start = try tab.note("a").frame
        clip.scroll(to: CGPoint(x: clip.bounds.origin.x, y: clip.bounds.origin.y + 120))
        // At once, with no turn of the run loop in between.
        #expect(try abs(offset()) < 2)
        #expect(try tab.note("a").frame.minY != start.minY)
        #expect(try tab.note("a").frame.width == start.width)
        tab.view.scaleFactor *= 1.1
        try await tab.settle()
        #expect(try abs(offset()) < 2)
        // Zoomed far in by hand: a marker at the view's edge, and a new size doesn't undo the zoom.
        tab.view.scaleFactor *= 3
        try await tab.settle()
        let zoomed = tab.view.scaleFactor
        tab.view.go(to: CGRect(x: 0, y: 200, width: 10, height: 200), on: try tab.pdfPage)
        try await tab.settle()
        #expect(tab.view.notes.arranged.allSatisfy { $0.key.kind == .marker && tab.view.bounds.minX <= $0.frame.minX })
        tab.window.setContentSize(NSSize(width: 900, height: 700))
        try await tab.settle()
        #expect(tab.view.scaleFactor == zoomed)
    }

    @Test func theWheelOverACardScrollsThePages() async throws {
        let tab = try await Tab([noted("A field guide", "a")])
        defer { tab.window.close() }
        let clip = try #require(tab.view.documentView?.enclosingScrollView?.contentView)
        let before = clip.bounds.origin.y
        let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                         wheel1: -80, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)))
        try tab.note("a").scrollWheel(with: wheel)
        try await wait("scrolled") { clip.bounds.origin.y != before }
    }

    @Test func resizingFitsAgainAndKeepsThePlace() async throws {
        let tab = try await Tab([noted("A field guide", "a")])
        defer { tab.window.close() }
        #expect(try tab.note("a").key.kind == .card)
        tab.window.setContentSize(NSSize(width: 420, height: 700))
        try await wait("markers") { try tab.note("a").key.kind == .marker }
        tab.window.setContentSize(NSSize(width: 1100, height: 700))
        try await wait("cards") { try tab.note("a").key.kind == .card }
        #expect(try tab.pageBox.minY >= -2)
    }

    @Test func manyNotesOnlyMakeCardsNearTheView() async throws {
        let tab = try await Tab([], pages: Array(repeating: PreviewPDF.pages[0], count: 30), height: 700)
        defer { tab.window.close() }
        for page in 0..<30 {
            let text = try #require(tab.view.document?.page(at: page)?.string) as NSString
            for words in ["field", "Paper", "fibres", "Grain", "sheet", "fold", "Tear", "straight", "Weight", "Office"] {
                let range = text.range(of: words)
                tab.reader.selection = [PageSpan(page: page, range: range.location..<range.upperBound)]
                tab.reader.highlightSelection()
                tab.reader.setNote("note \(page)", of: try #require(tab.reader.marks.last?.id))
            }
        }
        try await wait("saved", seconds: 30) { !tab.reader.isSaving }
        try await wait("cards") { !tab.view.notes.arranged.isEmpty }
        try await tab.settle()
        #expect(tab.reader.marks.count == 300)
        #expect(tab.view.notes.arranged.count <= 40, "\(tab.view.notes.arranged.count)")
        let clock = ContinuousClock()
        let clip = try #require(tab.view.documentView?.enclosingScrollView?.contentView)
        var slowest = Duration.zero
        for _ in 0..<60 {
            slowest = max(slowest, clock.measure {
                clip.scroll(to: CGPoint(x: clip.bounds.origin.x, y: clip.bounds.origin.y + 40))
            })
        }
        print("PDFSCROLL slowest step \(slowest)")
        #expect(slowest < .milliseconds(100))
    }
}
