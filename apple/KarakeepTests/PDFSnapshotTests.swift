import AppKit
import KarakeepKit
import PDFKit
import SwiftUI
import Testing
@testable import Karakeep

/// Pictures of the PDF tab for looking at, made only when asked:
///
///     TEST_RUNNER_PDF_SHOTS=1 xcodebuild test … -only-testing:KarakeepTests/PDFSnapshotTests
///
/// The test host is sandboxed, so they are attached to the test results:
///
///     xcrun xcresulttool export attachments --path <result bundle> --output-path <folder>
///
/// PDFKit doesn't draw its pages into an offscreen window, so they are drawn here with `PDFPage.draw` (which runs the
/// marks' own drawing) where the view has them; the notes and the toolbar are laid back on top. With `PDF_WINDOW` set
/// too, each window also waits a moment and prints its number, for `screencapture -l` from outside.
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PDF_SHOTS"] != nil))
struct PDFSnapshotTests {
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua]) func shots(appearance: NSAppearance.Name) async throws {
        let name = appearance == .aqua ? "light" : "dark"
        func stored(_ text: String, _ id: String, _ color: HighlightColor = .yellow, _ note: String? = nil) -> Highlight {
            Highlight(id: id, bookmarkId: "b3", startOffset: 0, endOffset: 0, color: color, text: text, note: note)
        }
        let sides = [
            stored("A field guide", "title", .yellow, "Start here."),
            stored("Grain runs the way the fibres settled", "grain", .red, "Check this on the walking map."),
            stored("Weight is given", "weight", .blue, "gsm, not pounds."),
            stored("80 gsm", "gsm", .green, "Our printer takes up to 120."),
            stored("A sentence from an earlier edition of this guide.", "gone", .blue, "Where did this go?"),
        ]
        let long = "A longer note that runs well past four lines, to see where it is cut and that the ellipsis shows. "
            + "It goes on about grain, weight, damp walls and posters that ripple on wet days."
        let crowded = [
            stored("Paper is made", "a", .yellow, long), stored("of fibres", "b", .green, "Short."),
            stored("lie in a mat", "c", .red, long), stored("Grain runs", "d", .blue, "Also short."),
        ]

        for width in [1100.0, 560] {
            let tab = try await tab(sides, width: width, appearance: appearance, beside: false)
            try await snapshot(tab, "\(name)-0-dots-\(Int(width))")
            tab.view.notes.hovered = "grain"
            try await snapshot(tab, "\(name)-0-dots-\(Int(width))-pointed")
            tab.reader.openNote("grain")
            try await snapshot(tab, "\(name)-0-dots-\(Int(width))-open")
            tab.window.close()
        }

        var tab = try await tab(sides, width: 1400, appearance: appearance)
        try await snapshot(tab, "\(name)-1-both-sides")
        tab.view.notes.hovered = "grain"
        try await snapshot(tab, "\(name)-2-hovered")
        tab.window.close()

        tab = try await self.tab(crowded, width: 1400, appearance: appearance)
        try await snapshot(tab, "\(name)-3-crowded")
        tab.reader.openNote("c")
        try await snapshot(tab, "\(name)-4-chosen")
        tab.reader.closeNote(save: false)
        // A failed save and one still on its way.
        tab.api.fail(.unreachable)
        tab.reader.setNote("This one did not get there.", of: "b")
        try await wait("failed") { !tab.reader.failed.isEmpty }
        tab.reader.openNote("b")
        try await snapshot(tab, "\(name)-5-chosen-failed")
        tab.window.close()

        tab = try await self.tab(sides, width: 860, appearance: appearance)
        try await snapshot(tab, "\(name)-6-middling")
        tab.window.close()

        tab = try await self.tab(sides, width: 480, appearance: appearance)
        try await snapshot(tab, "\(name)-7-narrow")
        tab.reader.openNote("gsm")
        try await snapshot(tab, "\(name)-8-narrow-open")
        tab.reader.closeNote(save: false)
        tab.api.hold()
        func select(_ words: String) throws {
            let page = try #require(tab.view.document?.page(at: 0))
            let range = (try #require(page.string) as NSString).range(of: words)
            tab.view.setCurrentSelection(page.selection(for: range), animate: false)
        }
        try select("postcard is three or four times")
        tab.reader.selection = tab.view.selectedSpans
        tab.reader.highlightSelection()
        try await wait("used") { tab.view.currentSelection == nil }
        try select("Tear a strip")
        try await wait("toolbar") { tab.reader.selectionBox != nil }
        try await snapshot(tab, "\(name)-9-narrow-toolbar")
        tab.api.release()
        tab.window.close()

        try await popover(UnplacedList(marks: tab.reader.unplaced), "\(name)-10-unplaced-list", appearance: appearance)
    }

    /// The card over the page: being written, answered, answered another way, and without a key; then the toolbar and the key's field.
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua]) func explained(appearance: NSAppearance.Name) async throws {
        let name = appearance == .aqua ? "light" : "dark"
        let model = StandInExplainer()
        model.reply { style in
            .success(style == .simpler
                ? Explanation(text: "Paper has lines inside, and it likes to bend along them.", quote: nil)
                : Explanation(text: "Paper has a direction, like wood. Its fibres settle one way while the sheet is made, so it folds "
                    + "cleanly along them and cracks when it is folded across.",
                              quote: "Tear a strip each way: the straight tear shows the grain."))
        }
        let marks = [Highlight(id: "gsm", bookmarkId: "b3", startOffset: 0, endOffset: 0, text: "80 gsm", note: "Ours takes 120.")]
        let tab = try await tab(marks, width: 760, appearance: appearance, beside: false, model: model)
        let explainer = tab.reader.explainer
        func select(_ words: String) async throws {
            let page = try #require(tab.view.document?.page(at: 0))
            let place = try #require(tab.reader.text?.find(words)?.first, "\(words)")
            tab.view.setCurrentSelection(page.selection(for: NSRange(place.range)), animate: false)
            try await wait("toolbar") { tab.reader.selectionBox != nil }
        }
        try await select("Grain runs the way the fibres settled")
        try await snapshot(tab, "explain-\(name)-1-toolbar")
        model.hold()
        tab.reader.explainSelection()
        try await snapshot(tab, "explain-\(name)-2-writing")
        model.release()
        try await wait("answer") { explainer.phase != .writing }
        try await snapshot(tab, "explain-\(name)-3-answer")
        explainer.choose(.simpler)
        try await wait("simpler") { explainer.phase != .writing }
        try await snapshot(tab, "explain-\(name)-4-simpler")
        model.reply { _ in .failure(.noKey) }
        try await select("Office paper is near")
        tab.reader.explainSelection()
        try await wait("no key") { explainer.phase != .writing }
        try await snapshot(tab, "explain-\(name)-5-no-key")
        tab.window.close()

        for (saved, state) in [(false, "empty"), (true, "saved")] {
            let key = GeminiKey(store: InMemoryCredentialStore()) { _ in nil }
            if saved { await key.save("k") }
            let settings = AccountCardView(user: PreviewSession.user, key: key).environment(PreviewSession.make(signedIn: true))
                .frame(width: 600, height: 520).background(Color.kk.paper)
            try await popover(settings, "explain-\(name)-6-settings-\(state)", appearance: appearance)
        }
    }

    /// The card of a citation: looked up, found, saved, not found and not reached; then the way back.
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua]) func cited(appearance: NSAppearance.Name) async throws {
        let name = appearance == .aqua ? "light" : "dark"
        let model = StandInExplainer(), finder = StandInFinder()
        model.reply(reason: "Cited as the source of the claim that a sheet's grain is set while it is made.")
        let marks = [Highlight(id: "gsm", bookmarkId: "b3", startOffset: 0, endOffset: 0, text: "80 gsm", note: "Ours takes 120.")]
        let tab = try await tab(marks, width: 760, appearance: appearance, beside: false, model: model, finder: finder)
        tab.view.go(to: Destination(page: 1, x: nil, y: 640))
        let lookup = tab.reader.lookup
        func open(_ number: Int) throws {
            let links = try #require(tab.view.document?.page(at: 1)).annotations.filter { $0.type == "Link" }
                .sorted { ($1.bounds.midY, $0.bounds.minX) < ($0.bounds.midY, $1.bounds.minX) }
            tab.reader.open(try #require(tab.reader.citation(of: links[number])))
        }
        finder.reply(.success(PreviewCitations.new))
        finder.hold()
        model.holdReasons()
        try open(1)
        try await snapshot(tab, "cite-\(name)-1-looking")
        finder.release()
        model.releaseReasons()
        try await wait("found") { lookup.saving == .notSaved && lookup.reason != nil }
        try await snapshot(tab, "cite-\(name)-2-found")
        tab.api.fail(.unreachable)
        lookup.save()
        try await wait("failed") { lookup.saving == .failed }
        try await snapshot(tab, "cite-\(name)-3-not-saved")
        finder.reply(.success(PreviewCitations.saved))
        try open(0)
        try await wait("saved") { lookup.saving == .saved("b7") }
        try await snapshot(tab, "cite-\(name)-4-in-library")
        model.reply(reason: nil)
        finder.reply(.success(nil))
        try open(2)
        try await wait("not found") { lookup.phase == .notFound }
        try await snapshot(tab, "cite-\(name)-5-not-found")
        finder.reply(.failure(.unavailable))
        try open(2)
        try await wait("unavailable") { lookup.phase == .unavailable }
        try await snapshot(tab, "cite-\(name)-6-unavailable")
        tab.reader.showInReferences()
        try await snapshot(tab, "cite-\(name)-7-way-back")
        tab.window.close()
    }

    private struct Tab {
        let api: PDFAPI
        let reader: PDFReader
        let host: NSView
        let window: NSWindow
        let view: MarkedPDFView
    }

    private func tab(_ highlights: [Highlight], width: CGFloat, appearance: NSAppearance.Name,
                     beside: Bool = true, model: any ExplainModel = StandInExplainer(),
                     finder: any CitedPaperFinding = SamplePaperFinder()) async throws -> Tab {
        let api = PDFAPI(highlights: highlights)
        let reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"), library: Library(client: api), explaining: model, finding: finder)
        reader.load()
        try await wait("load") { reader.text != nil && !reader.marks.contains { $0.place == .unknown } }
        let host = NSHostingView(rootView: PDFReaderView(reader: reader, notesBeside: .constant(beside)).background(Color.kk.paperRaised))
        host.sizingOptions = []
        let window = window(host, size: CGSize(width: width, height: 700), appearance: appearance)
        func find(_ view: NSView) -> MarkedPDFView? { view as? MarkedPDFView ?? view.subviews.lazy.compactMap(find).first }
        try await wait("view") { find(host)?.document != nil }
        let view = try #require(find(host))
        try await wait("notes") { !view.notes.arranged.isEmpty }
        return Tab(api: api, reader: reader, host: host, window: window, view: view)
    }

    private func snapshot(_ tab: Tab, _ name: String) async throws {
        try await snapshot(tab.host, name, pages: tab.view, reader: tab.reader)
        guard ProcessInfo.processInfo.environment["PDF_WINDOW"] != nil else { return }
        print("PDFWINDOW \(name) \(tab.window.windowNumber)")
        fflush(stdout)
        try await Task.sleep(for: .seconds(1.5))
    }

    private func window(_ host: NSView, size: CGSize, appearance: NSAppearance.Name) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.setContentSize(size)
        window.orderBack(nil)
        return window
    }

    private func popover(_ view: some View, _ name: String, appearance: NSAppearance.Name) async throws {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let size = host.fittingSize
        host.sizingOptions = []
        let window = window(host, size: size, appearance: appearance)
        defer { window.close() }
        try await snapshot(host, name, size: size)
    }

    private func snapshot(_ view: NSView, _ name: String, size: CGSize? = nil, pages: MarkedPDFView? = nil,
                          reader: PDFReader? = nil) async throws {
        // Long enough for layout and animations to end; there is nothing to ask.
        try await Task.sleep(for: .milliseconds(500))
        // An offscreen window now and then shrinks to nothing around a popover's content.
        if let size { view.window?.setContentSize(size) }
        view.layoutSubtreeIfNeeded()
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds), "\(name) \(view.bounds)")
        view.cacheDisplay(in: view.bounds, to: image)
        if let pages, let reader { try draw(pages, of: reader, into: image, of: view) }
        let data = try #require(image.representation(using: .png, properties: [:]))
        Attachment.record(data, named: "\(name).png")
    }

    private func draw(_ pdf: MarkedPDFView, of reader: PDFReader, into image: NSBitmapImageRep, of host: NSView) throws {
        let graphics = try #require(NSGraphicsContext(bitmapImageRep: image))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = graphics
        let context = graphics.cgContext
        let frame = pdf.convert(pdf.bounds, to: host)
        // The hosting view counts from the top, the bitmap from the bottom.
        func flipped(_ rect: CGRect) -> CGRect {
            host.isFlipped ? CGRect(x: rect.minX, y: host.bounds.height - rect.maxY, width: rect.width, height: rect.height) : rect
        }
        context.clip(to: flipped(frame))
        let document = try #require(pdf.document)
        for index in 0..<document.pageCount {
            let page = try #require(document.page(at: index))
            let box = flipped(pdf.convert(pdf.convert(page.bounds(for: .cropBox), from: page), to: host))
            guard box.intersects(flipped(frame)) else { continue }
            context.saveGState()
            context.translateBy(x: box.minX, y: box.minY)
            context.scaleBy(x: box.width / page.bounds(for: .cropBox).width, y: box.height / page.bounds(for: .cropBox).height)
            context.setFillColor(.white)
            context.fill(CGRect(origin: .zero, size: page.bounds(for: .cropBox).size))
            page.draw(with: .cropBox, to: context)
            context.restoreGState()
        }
        // The notes are over the pages.
        context.resetClip()
        let notes = try #require(pdf.notes.bitmapImageRepForCachingDisplay(in: pdf.notes.bounds))
        pdf.notes.cacheDisplay(in: pdf.notes.bounds, to: notes)
        notes.draw(in: flipped(frame), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        guard reader.selectionBox != nil || reader.openCard != nil else { return }
        // The selection as PDFKit would tint it, then the toolbar where the app puts it.
        if let selection = pdf.currentSelection, let page = selection.pages.first {
            context.setFillColor(NSColor.selectedTextBackgroundColor.withAlphaComponent(0.5).cgColor)
            context.setBlendMode(.multiply)
            context.fill(flipped(pdf.convert(pdf.convert(selection.bounds(for: page), from: page), to: host)))
            context.setBlendMode(.normal)
        }
        let overlay = NSHostingView(rootView: SelectionOverlay(reader: reader, topInset: 0)
            .overlay { WordsCardOverlay(reader: reader, topInset: 0) })
        overlay.sizingOptions = []
        let window = window(overlay, size: frame.size, appearance: host.effectiveAppearance.name)
        defer { window.close() }
        window.backgroundColor = .clear
        window.isOpaque = false
        overlay.layoutSubtreeIfNeeded()
        // The card grows out of its words.
        RunLoop.main.run(until: .now + 0.5)
        let toolbar = try #require(overlay.bitmapImageRepForCachingDisplay(in: overlay.bounds))
        overlay.cacheDisplay(in: overlay.bounds, to: toolbar)
        toolbar.draw(in: flipped(frame), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
    }
}
