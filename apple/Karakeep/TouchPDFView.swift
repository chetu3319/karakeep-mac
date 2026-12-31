#if os(iOS)
import KarakeepKit
import PDFKit
import SwiftUI
import UIKit

/// `PDFView` with the reader's marks on it, a dot for each note, and the marks' own items in the selection's menu. A tap on a dot
/// or on marked words opens the note.
final class TouchPDFView: PDFView {
    private weak var reader: PDFReader?
    private let place: NotePlace
    private var drawn: [PDFReader.Mark.ID: (look: MarkAnnotation.Look, spans: [PageSpan], lines: [MarkAnnotation])] = [:]
    private var selectionsUsed: Int
    private let links = PDFLinks()
    private let dots = UIView()
    private let beside = TouchNoteColumns()
    private var widest: CGFloat = 0
    /// Smaller than the pane's width, with room for notes beside the pages.
    private var isFittedToNotes = false
    private var zoomedByHand = false
    private var fitting = false
    /// Cards beside the pages, which make room for them, rather than dots on them.
    var notesBeside = false {
        didSet {
            guard notesBeside != oldValue else { return }
            zoomedByHand = false
            refit()
            arrange()
        }
    }
    /// Over the pages with the dots: PDFKit goes on showing an annotation that we draw after it has been taken away.
    private let colorLayers = Dictionary(uniqueKeysWithValues: HighlightColor.allCases.map { ($0, CAShapeLayer()) })
    private let pendingLayer = CAShapeLayer()
    private let flashLayer = CAShapeLayer()
    /// Over the words of the open card.
    private let heldLayer = CAShapeLayer()
    private var held: (spans: [PageSpan], isAI: Bool, lines: [(PDFPage, CGRect)]) = ([], false, [])
    private var seen = 0
    /// An explanation's source just gone to.
    private var sighted: [(PDFPage, CGRect)] = []
    /// The mark just gone to.
    private var flashing: PDFReader.Mark.ID?
    private var dotViews: [PDFReader.Mark.ID: NoteDotView] = [:]
    private var watching: [NSKeyValueObservation] = []
    private var settling: Task<Void, Never>?
    private var hadSelection = false
    private var isOnDark = false
    private let tapRules = TapRules()
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
    /// The pages as they are in the file, whatever the theme.
    var originalColors = false {
        didSet { if originalColors != oldValue { tint() } }
    }

    init(reader: PDFReader, place: NotePlace) {
        self.reader = reader
        self.place = place
        selectionsUsed = reader.selectionsUsed
        super.init(frame: .zero)
        displayMode = .singlePageContinuous
        displayDirection = .vertical
        backgroundColor = UIColor(Color.kk.paperSunk)
        delegate = links
        dots.isUserInteractionEnabled = false
        pendingLayer.fillColor = nil
        for layer in Array(colorLayers.values) + [heldLayer, flashLayer, pendingLayer] { dots.layer.addSublayer(layer) }
        dots.addSubview(beside)
        place.resized = { [weak self] in self?.arrange() }
        tapRules.view = self
        tap.delegate = tapRules
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)
        NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: self)
        NotificationCenter.default.addObserver(self, selector: #selector(scaled), name: .PDFViewScaleChanged, object: self)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: TouchPDFView, _) in view.tint() }
        reader.placeAtTop = { [weak self] in self?.placeAtTop }
        reader.paneHeight = { [weak self] in self?.bounds.height ?? 0 }
        place.scroll = { [weak self] by in
            guard let scroller = self?.scroller else { return }
            scroller.setContentOffset(CGPoint(x: scroller.contentOffset.x, y: scroller.contentOffset.y + by), animated: true)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var scroller: UIScrollView? { subviews.lazy.compactMap { $0 as? UIScrollView }.first }

    func show(_ document: PDFDocument) {
        guard self.document !== document else { return }
        drawn = [:]
        self.document = document
        widest = (0..<document.pageCount).compactMap { document.page(at: $0)?.shownBox.width }.max() ?? 0
        (isFittedToNotes, zoomedByHand) = (false, false)
        // After the document, so that it is fitted to the width.
        autoScales = true
        addSubview(dots)
        // The scroll view is made with the document.
        watching = scroller.map { scroller in
            [scroller.observe(\.contentOffset, options: [.old, .new]) { [weak self] scroller, change in
                MainActor.assumeIsolated {
                    // PDFKit forgets the toolbar when it lays itself out, as when a sheet or the keyboard comes, and puts a page
                    // that was at rest below it up under it.
                    if let old = change.oldValue, let new = change.newValue, old.y < 0, new.y == 0, !scroller.isTracking,
                       !scroller.isDecelerating {
                        scroller.contentOffset.y = old.y
                    } else if let self, self.settling != nil, !scroller.isTracking, !self.isAtTop(scroller) {
                        self.putAtTop(scroller)
                    } else {
                        self?.arrange()
                    }
                }
            }]
        } ?? []
        tint()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Not part of the pane's own animation, in which the pages and the notes would go different ways.
        UIView.performWithoutAnimation {
            dots.frame = bounds
            beside.frame = dots.bounds
            refit()
            arrange()
            showSought()
        }
    }

    /// Dark pages in dark mode, unless the file's own colours are wanted.
    private func tint() {
        let isDark = !originalColors && traitCollection.userInterfaceStyle == .dark
        let isOnDark = DarkPages.set(isDark, on: self) && isDark
        guard isOnDark != self.isOnDark else { return }
        self.isOnDark = isOnDark
        if let reader { update(reader.marks) }
    }

    // MARK: Marks

    /// Changes only the annotations that differ.
    func update(_ marks: [PDFReader.Mark]) {
        var wanted: Set<PDFReader.Mark.ID> = []
        for mark in marks {
            guard case .at(let spans) = mark.place else { continue }
            wanted.insert(mark.id)
            let look = MarkAnnotation.Look(color: mark.color, pending: mark.isPending, isOnDark: isOnDark)
            if let old = drawn[mark.id] {
                if old.look == look, old.spans == spans { continue }
                remove(old.lines)
            }
            let fills = lines(of: spans).map { page, line in
                let fill = MarkAnnotation(markID: mark.id, line: line, look: look)
                page.addAnnotation(fill)
                return fill
            }
            drawn[mark.id] = (look, spans, fills)
        }
        for (id, old) in drawn where !wanted.contains(id) {
            remove(old.lines)
            drawn[id] = nil
        }
        refit()
        arrange()
        showSought()
    }

    /// Scrolls to the mark the reader asked for, a little above the middle, and flashes it once.
    private func showSought() {
        guard let reader, let mark = reader.sought, flashing != mark.id, !isHidden, bounds.height > 0,
              let first = drawn[mark.id]?.lines.first, let page = first.page else { return }
        flashing = mark.id
        reveal(first.line, on: page)
        // Not in the middle of an update of the view.
        Task { [weak self] in
            reader.soughtEnded(mark.id, found: true)
            try? await Task.sleep(for: DarkFill.flashTime)
            guard let self, flashing == mark.id else { return }
            flashing = nil
            arrange()
        }
    }

    /// Goes to a place, once each time it is asked for. Words are flashed.
    func look(at sight: PDFReader.Sight?) {
        guard let sight, sight.number > seen else { return }
        seen = sight.number
        guard case .words(let spans) = sight.place else {
            // Or it would go back to the top.
            settling?.cancel()
            settling = nil
            switch sight.place {
            case .destination(let destination): go(to: destination)
            case .top(let place, let words):
                let title = lines(of: words)
                if let (page, line) = title.first {
                    reveal(line, on: page, atTop: true)
                    flash(title, for: sight)
                } else if let page = document?.page(at: place.page) {
                    show(place, on: page)
                }
                reader?.contents.landed()
            case .words: break
            }
            return arrange()
        }
        let words = lines(of: spans)
        guard let (page, line) = words.first else { return }
        reveal(line, on: page)
        flash(words, for: sight)
    }

    private func flash(_ lines: [(PDFPage, CGRect)], for sight: PDFReader.Sight) {
        sighted = lines
        arrange()
        Task { [weak self] in
            try? await Task.sleep(for: DarkFill.flashTime)
            guard let self, seen == sight.number else { return }
            sighted = []
            arrange()
        }
    }

    func hold(_ spans: [PageSpan], isAI: Bool) {
        guard spans != held.spans || isAI != held.isAI else { return }
        held = (spans, isAI, lines(of: spans))
        arrange()
    }

    /// Under the toolbar, which lies over the pages.
    private var top: CGFloat { scroller?.adjustedContentInset.top ?? 0 }

    private var placeAtTop: Destination? {
        let point = CGPoint(x: 0, y: top)
        guard let document, let page = page(for: point, nearest: true) else { return nil }
        let place = convert(point, to: page)
        return Destination(page: document.index(for: page), x: place.x, y: place.y)
    }

    /// Back where the pane was.
    private func show(_ place: Destination, on page: PDFPage) {
        guard let scroller else { return }
        let point = convert(CGPoint(x: place.x ?? 0, y: place.y), from: page)
        let inset = scroller.adjustedContentInset
        var to = scroller.contentOffset
        to.y = max(-inset.top, min(to.y + point.y - top, scroller.contentSize.height + inset.bottom - bounds.height))
        if place.x != nil { to.x = max(-inset.left, min(to.x + point.x, scroller.contentSize.width + inset.right - bounds.width)) }
        scroller.setContentOffset(to, animated: false)
    }

    /// A little above the middle, or at the top.
    private func reveal(_ line: CGRect, on page: PDFPage, atTop: Bool = false) {
        guard let scroller else { return }
        // Or it would go back to the top.
        settling?.cancel()
        settling = nil
        let box = convert(line, from: page)
        let inset = scroller.adjustedContentInset
        var to = scroller.contentOffset
        to.y = max(-inset.top, min(to.y + (atTop ? box.minY - top - PDFReader.headingGap : box.midY - bounds.height * 0.4), scroller.contentSize.height + inset.bottom - bounds.height))
        // Zoomed in, it may be off to a side.
        if box.minX < 0 || box.maxX > bounds.width {
            to.x = max(-inset.left, min(to.x + box.midX - bounds.midX, scroller.contentSize.width + inset.right - bounds.width))
        }
        scroller.setContentOffset(to, animated: false)
        arrange()
    }

    private func remove(_ annotations: [PDFAnnotation]) {
        for annotation in annotations { annotation.page?.removeAnnotation(annotation) }
    }

    @objc private func scaled() {
        if isFittedToNotes, !fitting { zoomedByHand = true }
        arrange()
    }

    /// Leaves room beside the pages for the notes there are. Not while one is open, which would move the page under the reader, nor
    /// once they have zoomed for themselves.
    private func refit() {
        guard let reader, document != nil, reader.openID == nil, !zoomedByHand, !fitting, widest > 0, bounds.width > 0 else { return }
        var counts: [NoteGeometry.Side: Int] = [:]
        if notesBeside {
            for mark in reader.marks where reader.cardNote(of: mark) != nil {
                if let side = drawn[mark.id].flatMap({ NoteGeometry.place(of: $0.lines) })?.side { counts[side, default: 0] += 1 }
            }
        }
        let fit = NoteGeometry.fit(width: bounds.width, page: widest, notes: counts)
        var margins = pageBreakMargins
        margins.left = fit.left > 0 ? fit.left / fit.scale : NoteGeometry.margin
        margins.right = fit.right > 0 ? fit.right / fit.scale : NoteGeometry.margin
        if counts.isEmpty {
            guard isFittedToNotes else { return }
        } else {
            guard !isFittedToNotes || abs(scaleFactor - fit.scale) > 0.0005 || abs(pageBreakMargins.left - margins.left) > 0.05
                    || abs(pageBreakMargins.right - margins.right) > 0.05 else { return }
        }
        fitting = true
        defer { fitting = false }
        keepingPlace {
            pageBreakMargins = margins
            if counts.isEmpty {
                autoScales = true
            } else {
                autoScales = false
                minScaleFactor = fit.scale
                scaleFactor = fit.scale
            }
            layoutDocumentView()
        }
        isFittedToNotes = !counts.isEmpty
    }

    /// What is in the middle stays there, or the top at the top.
    private func keepingPlace(_ change: () -> Void) {
        guard let scroller else { return change() }
        if settling != nil || isAtTop(scroller) {
            change()
            return settleAtTop(scroller)
        }
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        let anchor = page(for: middle, nearest: true).map { ($0, convert(middle, to: $0)) }
        change()
        if let anchor { scroller.contentOffset.y += convert(anchor.1, from: anchor.0).y - middle.y }
    }

    /// Puts the dots at the ends of their marks, and says where the open one's words are.
    private func arrange() {
        guard let reader, document != nil else { return }
        var kept: [PDFReader.Mark.ID: NoteDotView] = [:]
        var taken: [CGRect] = []
        var open: [CGRect] = []
        let fills = Dictionary(uniqueKeysWithValues: HighlightColor.allCases.map { ($0, CGMutablePath()) })
        let dashes = CGMutablePath()
        let flash = CGMutablePath()
        var spots: [(order: (Int, CGFloat, CGFloat), spot: TouchNoteColumns.Spot)] = []
        // What is in view, and a screen either way. A book can have hundreds of marks, and this is done with every step of a scroll.
        let near = bounds.insetBy(dx: 0, dy: -bounds.height)
        var known: [PDFPage: Bool] = [:]
        func isNear(_ page: PDFPage) -> Bool {
            if let isNear = known[page] { return isNear }
            let isNear = convert(page.bounds(for: .cropBox), from: page).intersects(near)
            known[page] = isNear
            return isNear
        }
        for mark in reader.marks {
            guard let lines = drawn[mark.id]?.lines, let end = lines.last, let page = end.page,
                  mark.id == reader.openID || mark.id == flashing || lines.contains(where: { $0.page.map(isNear) == true }) else { continue }
            let boxes = lines.compactMap { line in line.page.map { convert(line.line, from: $0) } }
            if mark.id == reader.openID { open = boxes }
            if mark.id == flashing { flash.addRects(boxes) }
            if mark.isPending {
                dashes.addRects(boxes.map { $0.insetBy(dx: -scaleFactor, dy: -scaleFactor) })
            } else if isOnDark {
                fills[mark.color]?.addRects(boxes)
            }
            if notesBeside {
                if reader.cardNote(of: mark) != nil || mark.id == reader.openID, let place = NoteGeometry.place(of: lines),
                   let index = document?.index(for: place.page),
                   let joined = NoteGeometry.joinLine(place.lines.map { convert($0, from: place.page) }, side: place.side) {
                    let onPage = place.lines.map { $0.applying(place.page.transform(for: .cropBox)) }.reduce(CGRect.null) { $0.union($1) }
                    spots.append(((index, -onPage.maxY, onPage.minX), TouchNoteColumns.Spot(
                        mark: mark, note: reader.cardNote(of: mark), side: place.side, line: joined, lines: boxes,
                        page: convert(place.page.bounds(for: .cropBox), from: place.page), scale: scaleFactor)))
                }
                continue
            }
            guard reader.cardNote(of: mark) != nil else { continue }
            let dot = NoteGeometry.dot(after: convert(end.line, from: page), page: convert(page.bounds(for: .cropBox), from: page),
                                       taken: taken)
            taken.append(dot)
            let view = dotViews[mark.id] ?? NoteDotView()
            if view.superview == nil { dots.addSubview(view) }
            view.show(mark.color, isOpen: mark.id == reader.openID, note: reader.cardNote(of: mark), in: dot)
            kept[mark.id] = view
        }
        flash.addRects(sighted.map { convert($0.1, from: $0.0) })
        let words = held.lines.map { convert($0.1, from: $0.0) }
        let tint = CGMutablePath()
        tint.addRects(words)
        for (id, view) in dotViews where kept[id] == nil { view.removeFromSuperview() }
        dotViews = kept
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (color, layer) in colorLayers {
            layer.path = fills[color]
            layer.fillColor = MarkAnnotation.shade("mark-\(color.rawValue)", isOnDark: true).cgColor
        }
        heldLayer.path = tint
        // Over the words, unlike the Mac's, so `violet-soft` would hide them.
        heldLayer.fillColor = held.isAI
            ? MarkAnnotation.shade("violet", isOnDark: isOnDark).withAlphaComponent(isOnDark ? 0.38 : 0.22).cgColor
            : DarkFill.flash(isOnDark: isOnDark).cgColor
        flashLayer.path = flash
        flashLayer.fillColor = DarkFill.flash(isOnDark: isOnDark).cgColor
        pendingLayer.path = dashes
        pendingLayer.strokeColor = MarkAnnotation.shade("ink-muted", isOnDark: isOnDark).cgColor
        pendingLayer.lineWidth = Dots.pending.dotSize * scaleFactor
        pendingLayer.lineDashPattern = Dots.pending.style.dash.map { NSNumber(value: $0 * scaleFactor) }
        CATransaction.commit()
        let card = beside.arrange(spots.sorted { $0.order < $1.order }.map(\.spot), openID: reader.openID, openHeight: place.height,
                                  isOnDark: isOnDark)
        if place.card != card { place.card = card }
        if place.lines != open { place.lines = open }
        if let card = reader.openCard, card.lines != words { card.lines = words }
    }

    // MARK: Selection

    @objc private func selectionChanged() { reader?.selection = selectedSpans }

    /// Drops the selection when the reader has used it.
    func follow(selectionsUsed used: Int) {
        guard used != selectionsUsed else { return }
        selectionsUsed = used
        clearSelection()
    }

    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard !selectedSpans.isEmpty, reader?.hasNoText == false else { return }
        HighlightEditMenu.insert(into: builder) { [weak self] color, note in
            guard let self else { return }
            reader?.selection = selectedSpans
            reader?.highlightSelection(color, note: note)
        } explain: { [weak self] in
            guard let self else { return }
            reader?.selection = selectedSpans
            reader?.explainSelection()
        }
    }

    // MARK: Taps

    /// PDFKit's own recognizers ask the view, and its answers have changed from one system to the next. So the view answers nothing
    /// itself, and our tap asks this instead.
    private final class TapRules: NSObject, UIGestureRecognizerDelegate {
        weak var view: TouchPDFView?
        /// On a mark or a citation. PDFKit would bring up its menu to change or remove the drawing of the one, and go to the
        /// references from the other.
        private var isOurs = false

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view else { return false }
            // A tap that drops a selection does nothing else.
            view.hadSelection = !view.selectedSpans.isEmpty
            let point = touch.location(in: view)
            isOurs = !view.hadSelection && (view.citation(at: point) != nil || view.mark(at: point) != nil)
            return true
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            isOurs && other is UITapGestureRecognizer && other.view === view
        }
    }

    @objc private func tapped() {
        let point = tap.location(in: self)
        // A long press on marked words selects them, and ends as a tap.
        guard !hadSelection, selectedSpans.isEmpty else {
            reader?.closeNote(save: true)
            return
        }
        if let citation = citation(at: point) {
            reader?.open(citation)
        } else if let id = mark(at: point) {
            reader?.openNote(id)
        } else {
            if link(at: point) != nil { reader?.followedLink() }
            reader?.closeNote(save: true)
        }
    }

    /// The one under the finger, or the nearest within its reach where there is nothing else to tap.
    private func citation(at point: CGPoint) -> Citation? {
        if let link = link(at: point) { return reader?.citation(of: link) }
        guard mark(at: point) == nil, let page = page(for: point, nearest: false) else { return nil }
        let near = page.annotations.compactMap { link -> (link: PDFAnnotation, distance: CGFloat)? in
            guard link.isLinkWithin else { return nil }
            let box = convert(link.bounds, from: page)
            guard box.insetBy(dx: min(0, (box.width - 44) / 2), dy: min(0, (box.height - 44) / 2)).contains(point) else { return nil }
            return (link, hypot(box.midX - point.x, box.midY - point.y))
        }
        return near.min { $0.distance < $1.distance }.flatMap { reader?.citation(of: $0.link) }
    }

    private func mark(at point: CGPoint) -> PDFReader.Mark.ID? { beside.note(at: point) ?? dot(near: point) ?? markID(at: point) }

    /// The nearest within a finger's reach.
    private func dot(near point: CGPoint) -> PDFReader.Mark.ID? {
        func distance(_ view: UIView) -> CGFloat { hypot(view.center.x - point.x, view.center.y - point.y) }
        return dotViews.min { distance($0.value) < distance($1.value) }.flatMap { distance($0.value) <= 22 ? $0.key : nil }
    }

    // MARK: Fitting

    // PDFKit fits the pages anew when the pane's width changes, as when the sidebar goes. It then leaves the top of the first page
    // under the toolbar, so one that was at its top is put back there.

    override var frame: CGRect {
        get { super.frame }
        set { resize(to: newValue.width) { super.frame = newValue } }
    }

    override var bounds: CGRect {
        get { super.bounds }
        set { resize(to: newValue.width) { super.bounds = newValue } }
    }

    private func resize(to width: CGFloat, _ change: () -> Void) {
        guard width != super.bounds.width, let scroller else { return change() }
        let wasAtTop = settling != nil || isAtTop(scroller)
        // With notes beside them the pages are fitted by us, and at once.
        if isFittedToNotes { UIView.performWithoutAnimation(change) } else { change() }
        if wasAtTop { settleAtTop(scroller) }
    }

    private func isAtTop(_ scroller: UIScrollView) -> Bool { scroller.contentOffset.y <= 1 - scroller.adjustedContentInset.top }
    private func putAtTop(_ scroller: UIScrollView) { scroller.contentOffset.y = -scroller.adjustedContentInset.top }

    private func settleAtTop(_ scroller: UIScrollView) {
        putAtTop(scroller)
        // PDFKit moves the page a little after this, and the width may still be changing.
        settling?.cancel()
        settling = Task { [weak self, weak scroller] in
            do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
            if let self, let scroller { putAtTop(scroller) }
            self?.settling = nil
        }
    }
}

/// The same on a light page and a dark one, as the dots on a web page are.
private final class NoteDotView: UIView {
    private let ink = UIView()

    init() {
        super.init(frame: .zero)
        ink.backgroundColor = MarkAnnotation.shade("ink")
        addSubview(ink)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Note"
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ color: HighlightColor, isOpen: Bool, note: String?, in frame: CGRect) {
        backgroundColor = MarkAnnotation.shade("mark-\(color.rawValue)")
        // Not `frame`, which a transform changes.
        bounds = CGRect(origin: .zero, size: frame.size)
        center = CGPoint(x: frame.midX, y: frame.midY)
        layer.cornerRadius = frame.width / 2
        ink.frame = bounds.insetBy(dx: frame.width / 4, dy: frame.width / 4)
        ink.layer.cornerRadius = ink.frame.width / 2
        transform = isOpen ? CGAffineTransform(scaleX: 1.35, y: 1.35) : .identity
        accessibilityValue = note
    }
}
#endif
