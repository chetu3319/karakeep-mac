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
    /// Over the pages with the dots: PDFKit goes on showing an annotation that we draw after it has been taken away.
    private let colorLayers = Dictionary(uniqueKeysWithValues: HighlightColor.allCases.map { ($0, CAShapeLayer()) })
    private let pendingLayer = CAShapeLayer()
    private var dotViews: [PDFReader.Mark.ID: NoteDotView] = [:]
    private var watching: [NSKeyValueObservation] = []
    private var settling: Task<Void, Never>?
    private var hadSelection = false
    private var isOnDark = false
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
        for layer in Array(colorLayers.values) + [pendingLayer] { dots.layer.addSublayer(layer) }
        tap.delegate = self
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)
        NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: self)
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: .PDFViewScaleChanged, object: self)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: TouchPDFView, _) in view.tint() }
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
        dots.frame = bounds
        arrange()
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
        arrange()
    }

    private func remove(_ annotations: [PDFAnnotation]) {
        for annotation in annotations { annotation.page?.removeAnnotation(annotation) }
    }

    @objc private func moved() { arrange() }

    /// Puts the dots at the ends of their marks, and says where the open one's words are.
    private func arrange() {
        guard let reader, document != nil else { return }
        var kept: [PDFReader.Mark.ID: NoteDotView] = [:]
        var taken: [CGRect] = []
        var open: [CGRect] = []
        let fills = Dictionary(uniqueKeysWithValues: HighlightColor.allCases.map { ($0, CGMutablePath()) })
        let dashes = CGMutablePath()
        for mark in reader.marks {
            guard let lines = drawn[mark.id]?.lines, let end = lines.last, let page = end.page else { continue }
            let boxes = lines.compactMap { line in line.page.map { convert(line.line, from: $0) } }
            if mark.id == reader.openID { open = boxes }
            if mark.isPending {
                dashes.addRects(boxes.map { $0.insetBy(dx: -scaleFactor, dy: -scaleFactor) })
            } else if isOnDark {
                fills[mark.color]?.addRects(boxes)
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
        for (id, view) in dotViews where kept[id] == nil { view.removeFromSuperview() }
        dotViews = kept
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (color, layer) in colorLayers {
            layer.path = fills[color]
            layer.fillColor = MarkAnnotation.shade("mark-\(color.rawValue)", isOnDark: true).cgColor
        }
        pendingLayer.path = dashes
        pendingLayer.strokeColor = MarkAnnotation.shade("ink-muted", isOnDark: isOnDark).cgColor
        pendingLayer.lineWidth = Dots.pending.dotSize * scaleFactor
        pendingLayer.lineDashPattern = Dots.pending.style.dash.map { NSNumber(value: $0 * scaleFactor) }
        CATransaction.commit()
        if place.lines != open { place.lines = open }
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
        }
    }

    // MARK: Taps

    override func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard recognizer === tap else {
            // A tap on a mark would bring up PDFKit's own menu too, to change or remove what is only a drawing of the highlight.
            if recognizer is UITapGestureRecognizer, selectedSpans.isEmpty, mark(at: touch.location(in: self)) != nil { return false }
            return super.gestureRecognizer(recognizer, shouldReceive: touch)
        }
        // A tap that drops a selection does nothing else.
        hadSelection = !selectedSpans.isEmpty
        return true
    }

    override func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                                    shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        recognizer === tap || super.gestureRecognizer(recognizer, shouldRecognizeSimultaneouslyWith: other)
    }

    @objc private func tapped() {
        let point = tap.location(in: self)
        // A long press on marked words selects them, and ends as a tap.
        let id = hadSelection || !selectedSpans.isEmpty ? nil : mark(at: point)
        if let id { reader?.openNote(id) } else { reader?.closeNote(save: true) }
    }

    private func mark(at point: CGPoint) -> PDFReader.Mark.ID? { dot(near: point) ?? markID(at: point) }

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
        let wasAtTop = settling != nil || scroller.contentOffset.y <= 1 - scroller.adjustedContentInset.top
        change()
        guard wasAtTop else { return }
        // PDFKit moves the page a little after this, and the width may still be changing.
        settling?.cancel()
        settling = Task { [weak self, weak scroller] in
            do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
            if let scroller { scroller.contentOffset.y = -scroller.adjustedContentInset.top }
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
