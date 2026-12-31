#if os(macOS)
import AppKit
import KarakeepKit
import PDFKit
import SwiftUI

/// `PDFView` with the reader's marks on it, telling the reader what is selected and clicked, and where.
final class MarkedPDFView: PDFView {
    private(set) weak var reader: PDFReader?
    private var drawn: [PDFReader.Mark.ID: (look: MarkAnnotation.Look, spans: [PageSpan], lines: [MarkAnnotation], extras: [PDFAnnotation])] = [:]
    private var selectionsUsed = 0
    private var held: (spans: [PageSpan], isAI: Bool, tints: [CardWords]) = ([], false, [])
    private var seen = 0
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
        reader.placeAtTop = { [weak self] in self?.placeAtTop }
        reader.paneHeight = { [weak self] in self?.bounds.height ?? 0 }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ document: PDFDocument) {
        guard self.document !== document else { return }
        drawn = [:]
        fitted = nil
        zoomedByHand = false
        widest = (0..<document.pageCount).compactMap { document.page(at: $0)?.shownBox.width }.max() ?? 0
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
        guard let reader else { return }
        update(reader.marks)
        drawHeld()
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
        showSought()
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
        showSought()
    }

    /// Scrolls to the mark the reader asked for.
    private func showSought() {
        guard let reader, let mark = reader.sought, !isHidden, bounds.height > 0,
              let lines = drawn[mark.id]?.lines, reveal(lines.compactMap { line in line.page.map { ($0, line.line) } }) else { return }
        // Not in the middle of an update of the view.
        Task { reader.soughtEnded(mark.id, found: true) }
    }

    /// Goes to a place, once each time it is asked for.
    func look(at sight: PDFReader.Sight?) {
        guard let sight, sight.number > seen else { return }
        seen = sight.number
        switch sight.place {
        case .words(let spans): _ = reveal(lines(of: spans))
        case .destination(let destination): go(to: destination)
        case .top(let place, let words):
            let title = lines(of: words)
            if let (page, line) = title.first {
                scroll(CGPoint(x: line.midX, y: line.maxY), on: page, to: top - PDFReader.headingGap, showing: line)
                flash(title)
            } else if let page = document?.page(at: place.page) {
                scroll(CGPoint(x: place.x ?? 0, y: place.y), on: page, to: top, isLeft: place.x != nil)
            }
            reader?.contents.landed()
        }
    }

    /// Under the window's toolbar, which lies over the pages.
    private var top: CGFloat { bounds.maxY - (scrollClip?.enclosingScrollView?.contentInsets.top ?? 0) }

    private var placeAtTop: Destination? {
        let point = CGPoint(x: bounds.minX, y: top)
        guard let document, let page = page(for: point, nearest: true) else { return nil }
        let place = convert(point, to: page)
        return Destination(page: document.index(for: page), x: place.x, y: place.y)
    }

    /// Puts a point of a page at a height of the pane, and what should show in the middle if it is off to a side, as when zoomed in.
    private func scroll(_ point: CGPoint, on page: PDFPage, to height: CGFloat, showing line: CGRect? = nil, isLeft: Bool = false) {
        guard let clip = scrollClip else { return }
        let from = clip.convert(convert(point, from: page), from: self)
        let aim = clip.convert(CGPoint(x: isLeft ? bounds.minX : bounds.midX, y: height), from: self)
        let box = line.map { clip.convert(convert($0, from: page), from: self) }
        var to = clip.bounds
        to.origin.y += from.y - aim.y
        if isLeft || box.map({ $0.minX < to.minX || $0.maxX > to.maxX }) == true { to.origin.x += from.x - aim.x }
        clip.scroll(to: clip.constrainBoundsRect(to).origin)
        clip.enclosingScrollView?.reflectScrolledClipView(clip)
    }

    /// Puts the first of these a little above the middle, and flashes them once.
    private func reveal(_ lines: [(PDFPage, CGRect)]) -> Bool {
        guard scrollClip != nil, let (page, first) = lines.first else { return false }
        scroll(CGPoint(x: first.midX, y: first.midY), on: page, to: bounds.minY + bounds.height * 0.6, showing: first)
        flash(lines)
        return true
    }

    private func flash(_ lines: [(PDFPage, CGRect)]) {
        let flashes = lines.map { page, line -> PDFAnnotation in
            let flash = DarkFill(flash: line, isOnDark: notes.isOnDark)
            page.addAnnotation(flash)
            return flash
        }
        Task { [weak self] in
            try? await Task.sleep(for: DarkFill.flashTime)
            self?.remove(flashes)
        }
    }

    // MARK: The words of the open card

    func hold(_ spans: [PageSpan], isAI: Bool) {
        guard spans != held.spans || isAI != held.isAI else { return }
        (held.spans, held.isAI) = (spans, isAI)
        drawHeld()
        placeHeld()
        watchClicks()
    }

    private func drawHeld() {
        remove(held.tints)
        held.tints = lines(of: held.spans).map { page, line in
            let tint = CardWords(line: line, isAI: held.isAI, isOnDark: notes.isOnDark)
            page.addAnnotation(tint)
            return tint
        }
    }

    /// Tells the card where its words are now.
    private func placeHeld() {
        guard let card = reader?.openCard else { return }
        let lines = held.tints.compactMap { tint in tint.page.map { fromTop(convert(tint.bounds, from: $0)) } }
        if card.lines != lines { card.lines = lines }
    }

    private func remove(_ annotations: [PDFAnnotation]) {
        for annotation in annotations { annotation.page?.removeAnnotation(annotation) }
    }

    // MARK: Fitting

    /// How many notes go on each side.
    private var noteCounts: [NoteGeometry.Side: Int] {
        guard notesBeside, let reader else { return [:] }
        var counts: [NoteGeometry.Side: Int] = [:]
        for mark in reader.marks where reader.cardNote(of: mark) != nil {
            if let side = place(of: mark.id)?.side { counts[side, default: 0] += 1 }
        }
        return counts
    }

    private func place(of id: PDFReader.Mark.ID) -> (page: PDFPage, lines: [CGRect], side: NoteGeometry.Side)? {
        drawn[id].flatMap { NoteGeometry.place(of: $0.lines) }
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
        placeHeld()
    }

    private func fromTop(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: bounds.height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// While a note or another card is open, a press anywhere else in the window saves and closes it. Presses on the pages
    /// are seen to by their release, and those on notes open them. A scroll over the card is the pages'.
    private func watchClicks() {
        if reader?.openID == nil, reader?.openCard == nil {
            if let clickAway { NSEvent.removeMonitor(clickAway) }
            clickAway = nil
        } else if clickAway == nil {
            clickAway = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .scrollWheel]) { [weak self] event in
                guard let self else { return event }
                if event.type == .leftMouseDown {
                    pressed(event)
                } else if isOnCard(event), reader?.openCard?.scrolls != true {
                    scrollClip?.enclosingScrollView?.scrollWheel(with: event)
                    return nil
                }
                return event
            }
        }
    }

    private func isOnCard(_ event: NSEvent) -> Bool {
        guard let open = reader?.openCard, event.window === window else { return false }
        let point = convert(event.locationInWindow, from: nil)
        return open.card.contains(CGPoint(x: point.x, y: bounds.height - point.y))
    }

    func pressed(_ event: NSEvent) {
        guard let window, event.window === window, !isOnCard(event),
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
        // One card at a time.
        if reader?.openCard != nil { return notes.hovered = nil }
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

    @objc private func selectionChanged() {
        reader?.selection = selectedSpans
        if !isToolbarInPlace { settle(after: .milliseconds(150)) }
    }

    /// Scrolled or zoomed: the notes go with the pages at once; the toolbar hides until it is still again.
    @objc private func moved() {
        arrangeNotes()
        if !isToolbarInPlace { settle(after: .milliseconds(200)) }
    }

    /// `PDFView` also says that it has moved, or that the selection has changed, when neither has. The toolbar stays then.
    private var isToolbarInPlace: Bool {
        guard let shown = reader?.selectionBox, let now = box(lines(of: selectedSpans)) else { return false }
        return abs(shown.minX - now.minX) < 0.5 && abs(shown.minY - now.minY) < 0.5
            && abs(shown.width - now.width) < 0.5 && abs(shown.height - now.height) < 0.5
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
        if let link = link(at: convert(event.locationInWindow, from: nil)), !event.modifierFlags.contains(.control),
           let citation = reader?.citation(of: link) {
            // PDFKit would go to the references as soon as it is told.
            if isClick(event) {
                downAt = nil
                reader?.open(citation)
                return
            }
            // And it selects nothing from where it sees a link.
            link.shouldDisplay = false
            super.mouseDown(with: event)
            link.shouldDisplay = true
        } else {
            super.mouseDown(with: event)
        }
        // `PDFView` may follow the drag itself and keep the mouse up, which is then the last event.
        if let last = NSApp.currentEvent, last.type == .leftMouseUp, last.timestamp >= event.timestamp {
            released(at: convert(last.locationInWindow, from: nil), clicks: event.clickCount)
        }
    }

    /// Whether the button comes up where it went down. If it is dragged first, what follows is left for PDFKit, which selects.
    private func isClick(_ event: NSEvent) -> Bool {
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { return true }
            let (from, to) = (event.locationInWindow, next.locationInWindow)
            if hypot(to.x - from.x, to.y - from.y) >= 3 {
                NSApp.postEvent(next, atStart: true)
                return false
            }
        }
        return false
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
            if link(at: down) != nil { reader?.followedLink() }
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
    } explain: { [weak self] in
        guard let self else { return }
        reader?.selection = selectedSpans
        reader?.explainSelection()
    }
}
#endif
