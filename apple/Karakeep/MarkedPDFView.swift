#if os(macOS)
import AppKit
import KarakeepKit
import PDFKit
import SwiftUI

/// The colour on one line of a highlight. It is only ever on the copy on screen; the file is not changed.
///
/// PDFKit paints a highlight itself, over the page as a marker would, and on screen ignores a drawing of one's own.
final class MarkAnnotation: PDFAnnotation {
    struct Look: Equatable {
        var color: HighlightColor
        /// Not yet on the server: a dashed outline and no fill.
        var pending: Bool
        /// On a dark page.
        var isOnDark = false
    }

    private(set) var markID = ""
    private(set) var line = CGRect.zero
    private(set) var look = Look(color: .yellow, pending: false)

    convenience init(markID: String, line: CGRect, look: Look) {
        self.init(bounds: line, forType: .highlight, withProperties: nil)
        self.markID = markID
        self.line = line
        self.look = look
        // A dark page has a `DarkFill` to show it, as PDFKit's own would multiply it away. This one is still what is clicked.
        color = look.pending || look.isOnDark ? .clear : Self.shade("mark-\(look.color.rawValue)")
    }

    /// For the page there is, which may be light in dark mode.
    static func shade(_ token: String, isOnDark: Bool = false) -> NSColor {
        guard let value = Palette.tokens[token].flatMap({ Palette.parse(isOnDark ? $0.dark : $0.light) }) else { return .black }
        return NSColor(srgbRed: value.red / 255, green: value.green / 255, blue: value.blue / 255, alpha: value.alpha)
    }
}

/// Dashes around a highlight still saving, which its colour can't say. Dots under a noted one are drawn with the
/// line to its note (`NoteLayer`): PDFKit keeps an annotation's drawing at the page's own size, which blurs dots.
final class PendingOutline: PDFAnnotation {
    // Set once, before the annotation is on a page: PDFKit draws off the main actor.
    private(set) var line = CGRect.zero
    private var stroke = NSColor.clear.cgColor

    convenience init(line: CGRect, isOnDark: Bool) {
        // A stamp is one that PDFKit leaves to us, with room for the outline.
        self.init(bounds: line.insetBy(dx: -3, dy: -4), forType: .stamp, withProperties: nil)
        self.line = line
        stroke = MarkAnnotation.shade("ink-muted", isOnDark: isOnDark).cgColor
    }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard let page else { return }
        context.saveGState()
        defer { context.restoreGState() }
        page.transform(context, for: box)
        context.setStrokeColor(stroke)
        context.setLineWidth(Dots.pending.dotSize)
        context.setLineDash(phase: 0, lengths: Dots.pending.style.dash)
        context.stroke(line.insetBy(dx: -1, dy: -1))
    }
}

/// A mark's colour on a dark page: the theme's translucent one, over the words.
final class DarkFill: PDFAnnotation {
    // Set once, before the annotation is on a page: PDFKit draws off the main actor.
    private var fill = NSColor.clear.cgColor

    convenience init(line: CGRect, color: HighlightColor) {
        self.init(bounds: line, forType: .stamp, withProperties: nil)
        fill = MarkAnnotation.shade("mark-\(color.rawValue)", isOnDark: true).cgColor
    }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard let page else { return }
        context.saveGState()
        defer { context.restoreGState() }
        page.transform(context, for: box)
        context.setFillColor(fill)
        context.fill(bounds)
    }
}

/// PDFKit's dark mode, which Preview has too: print turned light on a dark page, sharp, with hues kept and pictures left alone.
/// It isn't in PDFKit's public headers (as of macOS 27), so it is asked for first; without it pages stay as they are in the file.
/// A filter over the pages does the same with public means, but blurs them.
enum DarkPages {
    private static let allows = "allowsDarkAppearanceContent"
    private static let paper = "darkModeBackgroundColor"

    /// False if this system can't.
    @MainActor static func set(_ isDark: Bool, on view: PDFView) -> Bool {
        guard view.responds(to: NSSelectorFromString("setAllowsDarkAppearanceContent:")),
              view.responds(to: NSSelectorFromString("setDarkModeBackgroundColor:")) else { return false }
        view.setValue(MarkAnnotation.shade("paper-raised", isOnDark: true), forKey: paper)
        view.setValue(isDark, forKey: allows)
        return true
    }
}

/// `PDFView` with the reader's marks on it, telling the reader what is selected and clicked, and where.
final class MarkedPDFView: PDFView {
    private weak var reader: PDFReader?
    private var drawn: [PDFReader.Mark.ID: (look: MarkAnnotation.Look, spans: [PageSpan], lines: [MarkAnnotation], extras: [PDFAnnotation])] = [:]
    private var selectionsUsed = 0
    private var downAt: CGPoint?
    private var laidOut = CGSize.zero
    private var settling: Task<Void, Never>?
    private let links = PDFLinks()
    let notes: NoteLayer
    /// The scale this view chose. Any other was chosen by hand, and is left alone.
    private var fitted: CGFloat?
    private var zoomedByHand = false
    private var fitting = false
    private var widest: CGFloat = 0
    private var clickAway: Any?
    /// Cards beside the pages, which make room for them, rather than dots on them.
    var notesBeside = false {
        didSet {
            guard notesBeside != oldValue else { return }
            notes.isBeside = notesBeside
            // Asked for, so even after a zoom by hand.
            if notesBeside { zoomedByHand = false }
            refit()
            arrangeNotes()
        }
    }
    var setNotesBeside: (Bool) -> Void = { _ in }
    /// The pages as they are in the file, whatever the theme.
    var originalColors = false {
        didSet { if originalColors != oldValue { tint() } }
    }
    var setOriginalColors: (Bool) -> Void = { _ in }

    init(reader: PDFReader) {
        self.reader = reader
        selectionsUsed = reader.selectionsUsed
        notes = NoteLayer(reader: reader)
        super.init(frame: .zero)
        displayMode = .singlePageContinuous
        displayDirection = .vertical
        // Fitted here, to leave room for the notes.
        autoScales = false
        backgroundColor = NSColor(Color.kk.paperSunk)
        delegate = links
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: self)
        center.addObserver(self, selector: #selector(scaled), name: .PDFViewScaleChanged, object: self)
        notes.scroll = { [weak self] in self?.scrollClip?.enclosingScrollView?.scrollWheel(with: $0) }
        notes.pages = { [weak self] in self?.documentView }
        notes.rearrange = { [weak self] in self?.arrangeNotes() }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ document: PDFDocument) {
        guard self.document !== document else { return }
        drawn = [:]
        fitted = nil
        zoomedByHand = false
        widest = (0..<document.pageCount).compactMap { document.page(at: $0).map { Self.shown($0).width } }.max() ?? 0
        self.document = document
        // Above the pages' scroll view.
        addSubview(notes)
        // The scroll view is made with the document.
        if let clip = scrollClip {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(moved),
                                                   name: NSView.boundsDidChangeNotification, object: clip)
        }
        tint()
        refit()
    }

    /// Dark pages in dark mode, unless the file's own colours are wanted.
    private func tint() {
        let isDark = !originalColors && effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let isOnDark = DarkPages.set(isDark, on: self) && isDark
        guard isOnDark != notes.isOnDark else { return }
        notes.isOnDark = isOnDark
        if let reader { update(reader.marks) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        tint()
    }

    private var scrollClip: NSClipView? {
        func find(_ view: NSView) -> NSClipView? {
            (view as? NSScrollView)?.contentView ?? view.subviews.lazy.compactMap(find).first
        }
        return find(self)
    }

    override func layout() {
        super.layout()
        notes.frame = bounds
        // Only a new size moves things. It is laid out again whenever the toolbar appears, which would hide it again.
        guard bounds.size != laidOut else { return }
        laidOut = bounds.size
        refit()
        moved()
    }

    // MARK: Marks

    /// Changes only the annotations that differ, so the page stays where it is.
    func update(_ marks: [PDFReader.Mark]) {
        var wanted: Set<PDFReader.Mark.ID> = []
        for mark in marks {
            guard case .at(let spans) = mark.place else { continue }
            wanted.insert(mark.id)
            let look = MarkAnnotation.Look(color: mark.color, pending: mark.isPending, isOnDark: notes.isOnDark)
            if let old = drawn[mark.id] {
                if old.look == look, old.spans == spans { continue }
                remove(old.lines + old.extras)
            }
            var fills: [MarkAnnotation] = []
            var extras: [PDFAnnotation] = []
            for (page, line) in lines(of: spans) {
                fills.append(MarkAnnotation(markID: mark.id, line: line, look: look))
                page.addAnnotation(fills[fills.count - 1])
                guard look.pending || look.isOnDark else { continue }
                extras.append(look.pending ? PendingOutline(line: line, isOnDark: look.isOnDark) : DarkFill(line: line, color: look.color))
                page.addAnnotation(extras[extras.count - 1])
            }
            drawn[mark.id] = (look, spans, fills, extras)
        }
        for (id, old) in drawn where !wanted.contains(id) {
            remove(old.lines + old.extras)
            drawn[id] = nil
        }
        refit()
        arrangeNotes()
        watchClicks()
    }

    private func remove(_ annotations: [PDFAnnotation]) {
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

    // MARK: Fitting

    /// A page's box as it is shown, turned if the page is.
    private static func shown(_ page: PDFPage) -> CGRect {
        page.bounds(for: .cropBox).applying(page.transform(for: .cropBox))
    }

    /// How many notes go on each side.
    private var noteCounts: [NoteGeometry.Side: Int] {
        guard notesBeside, let reader else { return [:] }
        var counts: [NoteGeometry.Side: Int] = [:]
        for mark in reader.marks where reader.cardNote(of: mark) != nil {
            if let side = place(of: mark.id)?.side { counts[side, default: 0] += 1 }
        }
        return counts
    }

    /// The page a mark's note belongs to, its lines there, and the side the note goes.
    private func place(of id: PDFReader.Mark.ID) -> (page: PDFPage, lines: [CGRect], side: NoteGeometry.Side)? {
        guard let all = drawn[id]?.lines, let page = all.first?.page else { return nil }
        let lines = all.filter { $0.page === page }.map(\.line)
        let turn = page.transform(for: .cropBox)
        let box = lines.reduce(CGRect.null) { $0.union($1.applying(turn)) }
        return (page, lines, NoteGeometry.side(of: box, page: Self.shown(page)))
    }

    /// Fits the pages to the width, leaving room for the notes there are. Not while one is open, which would move the
    /// page under the reader, nor once they have zoomed for themselves.
    func refit() {
        guard let document, let reader, reader.openID == nil, !zoomedByHand, widest > 0,
              let width = scrollClip?.frame.width, width > 0, bounds.height > 0 else { return }
        let fit = NoteGeometry.fit(width: width, page: widest, notes: noteCounts)
        var margins = pageBreakMargins
        margins.left = fit.left > 0 ? fit.left / fit.scale : NoteGeometry.margin
        margins.right = fit.right > 0 ? fit.right / fit.scale : NoteGeometry.margin
        guard abs(scaleFactor - fit.scale) > 0.0005 || abs(pageBreakMargins.left - margins.left) > 0.05
                || abs(pageBreakMargins.right - margins.right) > 0.05 else { return }
        // Keeps what is being read where it is: the top of the document if that shows, else what is in the middle.
        var anchor: (page: PDFPage, point: CGPoint, at: CGPoint)?
        if fitted != nil, let first = document.page(at: 0) {
            let top = CGPoint(x: first.bounds(for: .cropBox).minX, y: first.bounds(for: .cropBox).maxY)
            let at = convert(top, from: first)
            if at.y <= bounds.maxY {
                anchor = (first, top, at)
            } else {
                let middle = CGPoint(x: bounds.midX, y: bounds.midY)
                if let page = page(for: middle, nearest: true) { anchor = (page, convert(middle, to: page), middle) }
            }
        }
        let isFirst = fitted == nil
        fitting = true
        defer { fitting = false }
        pageBreakMargins = margins
        scaleFactor = fit.scale
        fitted = scaleFactor
        layoutDocumentView()
        guard let clip = scrollClip else { return }
        // The first time, the top: far enough up that the scroll view stops there.
        if isFirst, let first = document.page(at: 0) {
            let top = CGPoint(x: first.bounds(for: .cropBox).minX, y: first.bounds(for: .cropBox).maxY)
            anchor = (first, top, CGPoint(x: bounds.minX, y: -100_000))
        }
        if let anchor {
            let now = convert(anchor.point, from: anchor.page)
            let shift = clip.convert(now, from: self).y - clip.convert(anchor.at, from: self).y
            var bounds = clip.bounds
            bounds.origin.y += shift
            clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
            clip.enclosingScrollView?.reflectScrolledClipView(clip)
        }
    }

    @objc private func scaled() {
        if !fitting {
            if autoScales {
                // "Automatically Resize", from the menu.
                autoScales = false
                zoomedByHand = false
                refit()
            } else if let fitted, abs(scaleFactor - fitted) > 0.0005 {
                zoomedByHand = true
            }
        }
        moved()
    }

    // MARK: Notes

    /// Puts each note by its mark, for the pages in view and a screen either way.
    func arrangeNotes() {
        guard let reader, document != nil else { return }
        let near = bounds.insetBy(dx: 0, dy: -bounds.height)
        var pages: [PDFPage: CGRect] = [:]
        var spots: [(order: (Int, CGFloat, CGFloat), spot: NoteSpot)] = []
        for mark in reader.marks {
            let note = reader.cardNote(of: mark)
            guard note != nil || mark.id == reader.openID, let lines = drawn[mark.id]?.lines,
                  let page = lines.first?.page else { continue }
            var inView = false
            for page in lines.compactMap(\.page) {
                let box = pages[page] ?? convert(page.bounds(for: .cropBox), from: page)
                pages[page] = box
                inView = inView || box.intersects(near)
            }
            guard inView || mark.id == reader.openID, let box = pages[page], let place = place(of: mark.id),
                  let index = document?.index(for: page) else { continue }
            let onScreen = place.lines.map { fromTop(convert($0, from: page)) }
            guard let line = NoteGeometry.joinLine(onScreen, side: place.side) else { continue }
            let first = place.lines.map { $0.applying(page.transform(for: .cropBox)) }.reduce(CGRect.null) { $0.union($1) }
            let underlined = note == nil ? [] : lines.compactMap { annotation in
                annotation.page.map { fromTop(convert(annotation.line, from: $0)) }
            }
            spots.append(((index, -first.maxY, first.minX), NoteSpot(mark: mark, note: note ?? "", side: place.side,
                                                                     line: line, page: fromTop(box),
                                                                     scale: scaleFactor, underlined: underlined,
                                                                     lines: lines.compactMap { annotation in
                                                                         annotation.page.map { fromTop(convert(annotation.line, from: $0)) }
                                                                     })))
        }
        notes.arrange(spots.sorted { $0.order < $1.order }.map(\.spot))
    }

    private func fromTop(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: bounds.height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// While a note is open, a press anywhere else in the window saves and closes it. Presses on the pages are seen to
    /// by their release, and those on notes open them.
    private func watchClicks() {
        if reader?.openID == nil {
            if let clickAway { NSEvent.removeMonitor(clickAway) }
            clickAway = nil
        } else if clickAway == nil {
            clickAway = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                self?.pressed(event)
                return event
            }
        }
    }

    func pressed(_ event: NSEvent) {
        guard let window, event.window === window,
              let hit = window.contentView?.superview?.hitTest(event.locationInWindow),
              !hit.isDescendant(of: self) else { return }
        reader?.closeNote(save: true)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window == nil, let clickAway else { return }
        NSEvent.removeMonitor(clickAway)
        self.clickAway = nil
    }

    /// Tab from the pages goes to the first note.
    override func keyDown(with event: NSEvent) {
        guard event.keyCode == 48, !event.modifierFlags.contains(.shift), let first = notes.arranged.first,
              window?.makeFirstResponder(first) == true else { return super.keyDown(with: event) }
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        // Over a note the note says.
        if let hit = notes.hitTest(point) {
            if (hit as? NoteView)?.key.kind == .dot { NSCursor.pointingHand.set() }
        } else {
            notes.hovered = markID(at: point)
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        notes.hovered = nil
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

    /// Scrolled or zoomed: the notes go with the pages at once; the toolbar hides until it is still again.
    @objc private func moved() {
        arrangeNotes()
        settle(after: .milliseconds(200))
    }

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
    }

    /// The topmost mark under a point of the view, unless a link is there.
    private func markID(at point: CGPoint) -> PDFReader.Mark.ID? {
        guard let page = page(for: point, nearest: false) else { return nil }
        let onPage = convert(point, to: page)
        let here = page.annotations.filter { annotation in
            // A mark takes a press a little around its words.
            let slack = (annotation as? MarkAnnotation).map { $0.line.insetBy(dx: -1, dy: -2) }
            return (slack ?? annotation.bounds).contains(onPage)
        }
        if here.contains(where: { $0.url != nil || $0.destination != nil }) { return nil }
        let marks = here.compactMap { $0 as? MarkAnnotation }
        return marks.last?.markID
    }

    // MARK: Menu and links

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        // PDFKit's own menu would offer to open a link that we don't.
        if let page = page(for: point, nearest: false),
           let url = page.annotation(at: convert(point, to: page))?.url, !LinkPolicy.opensFromPDF(url) { return nil }
        let menu = super.menu(for: event) ?? NSMenu()
        addHighlightItems(to: menu)
        let beside = NSMenuItem(title: NotesBeside.title, action: #selector(toggleNotesBeside), keyEquivalent: "")
        beside.target = self
        beside.state = notesBeside ? .on : .off
        menu.addItem(.separator())
        menu.addItem(beside)
        let original = NSMenuItem(title: OriginalPageColors.title, action: #selector(toggleOriginalColors), keyEquivalent: "")
        original.target = self
        original.state = originalColors ? .on : .off
        menu.addItem(original)
        return menu
    }

    @objc private func toggleOriginalColors() { setOriginalColors(!originalColors) }
    @objc private func toggleNotesBeside() { setNotesBeside(!notesBeside) }

    func addHighlightItems(to menu: NSMenu) {
        guard !selectedSpans.isEmpty, reader?.hasNoText == false else { return }
        highlightMenu.add(to: menu)
    }

    private lazy var highlightMenu = HighlightMenu { [weak self] color, note in
        guard let self else { return }
        reader?.selection = selectedSpans
        reader?.highlightSelection(color, note: note)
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
#endif
