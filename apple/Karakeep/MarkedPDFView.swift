import AppKit
import KarakeepKit
import PDFKit
import SwiftUI

/// One line of a highlight, drawn by hand. It is only ever on the copy on screen; the file is not changed.
final class MarkAnnotation: PDFAnnotation {
    struct Look: Equatable {
        var color: HighlightColor
        var noted: Bool
        /// Not yet on the server: a dashed outline and no fill.
        var pending: Bool
    }

    // Set once, before the annotation is on a page: PDFKit draws off the main actor.
    private(set) var markID = ""
    private(set) var line = CGRect.zero
    private(set) var look = Look(color: .yellow, noted: false, pending: false)

    convenience init(markID: String, line: CGRect, look: Look) {
        // Room for the outline and the underline.
        self.init(bounds: line.insetBy(dx: -3, dy: -4), forType: .highlight, withProperties: nil)
        self.markID = markID
        self.line = line
        self.look = look
    }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard let page else { return }
        context.saveGState()
        defer { context.restoreGState() }
        page.transform(context, for: box)
        if look.pending {
            context.setStrokeColor(Self.color("ink-muted"))
            context.setLineWidth(Dots.pending.dotSize)
            context.setLineDash(phase: 0, lengths: Dots.pending.style.dash)
            context.stroke(line.insetBy(dx: -1, dy: -1))
        } else {
            // Multiplied, so the text under it stays as dark as it was.
            context.setBlendMode(.multiply)
            context.setFillColor(Self.color("mark-\(look.color.rawValue)"))
            context.fill(line)
            context.setBlendMode(.normal)
        }
        guard look.noted else { return }
        context.setStrokeColor(Self.color("ink-muted"))
        context.setLineWidth(Dots.note.dotSize)
        context.setLineCap(.round)
        context.setLineDash(phase: 0, lengths: Dots.note.style.dash)
        let y = line.minY - Dots.note.dotSize / 2
        context.strokeLineSegments(between: [CGPoint(x: line.minX + 1, y: y), CGPoint(x: line.maxX - 1, y: y)])
    }

    /// Always the light value: pages stay white in dark mode.
    private static func color(_ token: String) -> CGColor {
        guard let value = Palette.tokens[token].flatMap({ Palette.parse($0.light) }) else { return .black }
        return CGColor(srgbRed: value.red / 255, green: value.green / 255, blue: value.blue / 255, alpha: value.alpha)
    }
}

/// `PDFView` with the reader's marks on it, telling the reader what is selected and clicked, and where.
final class MarkedPDFView: PDFView {
    private weak var reader: PDFReader?
    private var drawn: [PDFReader.Mark.ID: (look: MarkAnnotation.Look, spans: [PageSpan], lines: [MarkAnnotation])] = [:]
    private var selectionsUsed = 0
    private var downAt: CGPoint?
    private var laidOut = CGSize.zero
    private var settling: Task<Void, Never>?
    private let links = PDFLinks()

    init(reader: PDFReader) {
        self.reader = reader
        selectionsUsed = reader.selectionsUsed
        super.init(frame: .zero)
        displayMode = .singlePageContinuous
        displayDirection = .vertical
        autoScales = true
        backgroundColor = NSColor(Color.kk.paperSunk)
        delegate = links
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: self)
        center.addObserver(self, selector: #selector(moved), name: .PDFViewScaleChanged, object: self)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ document: PDFDocument) {
        guard self.document !== document else { return }
        drawn = [:]
        self.document = document
        // The scroll view is made with the document.
        if let clip = scrollClip {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(moved),
                                                   name: NSView.boundsDidChangeNotification, object: clip)
        }
    }

    private var scrollClip: NSClipView? {
        func find(_ view: NSView) -> NSClipView? {
            (view as? NSScrollView)?.contentView ?? view.subviews.lazy.compactMap(find).first
        }
        return find(self)
    }

    override func layout() {
        super.layout()
        // Only a new size moves things. It is laid out again whenever the toolbar appears, which would hide it again.
        guard bounds.size != laidOut else { return }
        laidOut = bounds.size
        moved()
    }

    // MARK: Marks

    /// Changes only the annotations that differ, so the page stays where it is.
    func update(_ marks: [PDFReader.Mark]) {
        var wanted: Set<PDFReader.Mark.ID> = []
        for mark in marks {
            guard case .at(let spans) = mark.place else { continue }
            wanted.insert(mark.id)
            let look = MarkAnnotation.Look(color: mark.color, noted: mark.note != nil, pending: mark.isPending)
            if let old = drawn[mark.id] {
                if old.look == look, old.spans == spans { continue }
                remove(old.lines)
            }
            drawn[mark.id] = (look, spans, lines(of: spans).map { page, line in
                let annotation = MarkAnnotation(markID: mark.id, line: line, look: look)
                page.addAnnotation(annotation)
                return annotation
            })
        }
        for (id, old) in drawn where !wanted.contains(id) {
            remove(old.lines)
            drawn[id] = nil
        }
    }

    private func remove(_ annotations: [MarkAnnotation]) {
        for annotation in annotations { annotation.page?.removeAnnotation(annotation) }
    }

    private func lines(of spans: [PageSpan]) -> [(PDFPage, CGRect)] {
        spans.flatMap { span -> [(PDFPage, CGRect)] in
            guard let page = document?.page(at: span.page),
                  let selection = page.selection(for: NSRange(span.range)) else { return [] }
            return selection.selectionsByLine().compactMap { line in
                let bounds = line.bounds(for: page)
                return bounds.width > 0.5 ? (page, bounds) : nil
            }
        }
    }

    // MARK: Places on screen

    /// From the top left of the view, as SwiftUI counts. Nil if none of it is in view.
    private func box(_ parts: [(PDFPage, CGRect)]) -> CGRect? {
        let union = parts.reduce(CGRect.null) { $0.union(convert($1.1, from: $1.0)) }
        guard !union.isNull, union.intersects(bounds) else { return nil }
        return isFlipped ? union : CGRect(x: union.minX, y: bounds.height - union.maxY, width: union.width, height: union.height)
    }

    var selectedSpans: [PageSpan] {
        guard let document, let selection = currentSelection else { return [] }
        return selection.pages.compactMap { page -> PageSpan? in
            let ranges = (0..<selection.numberOfTextRanges(on: page)).map { selection.range(at: $0, on: page) }
                .filter { $0.location != NSNotFound && $0.length > 0 }
            guard let start = ranges.map(\.location).min(), let end = ranges.map(\.upperBound).max() else { return nil }
            return PageSpan(page: document.index(for: page), range: start..<end)
        }
        .sorted { $0.page < $1.page }
    }

    @objc private func selectionChanged() {
        reader?.selection = selectedSpans
        settle(after: .milliseconds(150))
    }

    /// Scrolled or zoomed: the toolbar hides until it is still again.
    @objc private func moved() { settle(after: .milliseconds(200)) }

    /// Publishes where things are once nothing has happened for a moment; never in the middle of a drag.
    private func settle(after delay: Duration) {
        settling?.cancel()
        if reader?.selectionBox != nil { Task { [weak reader] in reader?.selectionBox = nil } }
        settling = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            self?.publish()
        }
    }

    private func publish() {
        guard let reader else { return }
        if downAt != nil {
            // Still dragging. Once the button is up the press is over, whether or not the release came here.
            if NSEvent.pressedMouseButtons & 1 != 0 { return settle(after: .milliseconds(100)) }
            downAt = nil
        }
        let spans = selectedSpans
        reader.selection = spans
        reader.selectionBox = spans.isEmpty ? nil : box(lines(of: spans))
        publishOpenBox()
    }

    /// Where the open note's mark is. It keeps its last place if scrolled away, so the popover stays.
    func publishOpenBox() {
        guard let reader, let id = reader.openID, let lines = drawn[id]?.lines else { return }
        let parts = lines.compactMap { annotation in annotation.page.map { ($0, annotation.line) } }
        if let box = box(parts), box != reader.openBox { reader.openBox = box }
    }

    /// Drops the selection when the reader has used it.
    func follow(selectionsUsed used: Int) {
        guard used != selectionsUsed else { return }
        selectionsUsed = used
        clearSelection()
    }

    // MARK: Clicks

    override func mouseDown(with event: NSEvent) {
        downAt = convert(event.locationInWindow, from: nil)
        reader?.selectionBox = nil
        settling?.cancel()
        super.mouseDown(with: event)
        // `PDFView` may follow the drag itself and keep the mouse up, which is then the last event.
        if let last = NSApp.currentEvent, last.type == .leftMouseUp, last.timestamp >= event.timestamp {
            released(at: convert(last.locationInWindow, from: nil), clicks: event.clickCount)
        }
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        released(at: convert(event.locationInWindow, from: nil), clicks: event.clickCount)
    }

    /// A click without a drag opens a mark, so text can still be selected over one.
    private func released(at point: CGPoint, clicks: Int) {
        guard let down = downAt else { return }
        downAt = nil
        if clicks == 1, hypot(point.x - down.x, point.y - down.y) < 3, currentSelection?.string?.nonBlank == nil {
            click(at: down)
        } else {
            reader?.closeNote(save: true)
        }
        settle(after: .milliseconds(50))
    }

    /// Opens the mark there. Anywhere else is clicking away from an open note, whether or not its popover noticed.
    func click(at point: CGPoint) {
        guard let id = markID(at: point) else {
            reader?.closeNote(save: true)
            return
        }
        reader?.openNote(id)
        publishOpenBox()
    }

    /// The topmost mark under a point of the view, unless a link is there.
    private func markID(at point: CGPoint) -> PDFReader.Mark.ID? {
        guard let page = page(for: point, nearest: false) else { return nil }
        let onPage = convert(point, to: page)
        let here = page.annotations.filter { $0.bounds.contains(onPage) }
        if here.contains(where: { $0.url != nil || $0.destination != nil }) { return nil }
        let marks = here.compactMap { $0 as? MarkAnnotation }
        return marks.last { $0.line.insetBy(dx: -1, dy: -2).contains(onPage) }?.markID
    }

    // MARK: Menu and links

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        // PDFKit's own menu would offer to open a link that we don't.
        if let page = page(for: point, nearest: false),
           let url = page.annotation(at: convert(point, to: page))?.url, !LinkPolicy.opensFromPDF(url) { return nil }
        let menu = super.menu(for: event) ?? NSMenu()
        addHighlightItems(to: menu)
        return menu
    }

    func addHighlightItems(to menu: NSMenu) {
        guard !selectedSpans.isEmpty, reader?.hasNoText == false else { return }
        let colors = NSMenu()
        for color in HighlightColor.allCases {
            let item = NSMenuItem(title: color.rawValue.capitalized, action: #selector(highlightFromMenu), keyEquivalent: "")
            item.target = self
            item.representedObject = color.rawValue
            colors.addItem(item)
        }
        let highlight = NSMenuItem(title: "Highlight", action: nil, keyEquivalent: "")
        highlight.submenu = colors
        let note = NSMenuItem(title: "Add Note", action: #selector(noteFromMenu), keyEquivalent: "")
        note.target = self
        for (index, item) in [highlight, note, .separator()].enumerated() { menu.insertItem(item, at: index) }
    }

    @objc private func highlightFromMenu(_ item: NSMenuItem) {
        guard let color = (item.representedObject as? String).flatMap(HighlightColor.init) else { return }
        reader?.selection = selectedSpans
        reader?.highlightSelection(color)
    }

    @objc private func noteFromMenu() {
        reader?.selection = selectedSpans
        reader?.highlightSelection(note: true)
    }
}

/// Which links leave the app. Its own object: as its own delegate, `PDFView` calls itself for ever.
private final class PDFLinks: NSObject, @MainActor PDFViewDelegate {
    func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        if LinkPolicy.opensFromPDF(url) { NSWorkspace.shared.open(url) }
    }

    /// A link to another file goes nowhere.
    func pdfViewOpenPDF(_ sender: PDFView, forRemoteGoToAction action: PDFActionRemoteGoTo) {}
}
