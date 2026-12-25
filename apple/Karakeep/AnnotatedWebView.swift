import AppKit
import KarakeepKit
import WebKit

/// A page with the reader's notes beside it, as `MarkedPDFView` is for PDFs. The page is drawn in another process, so where its
/// marks are is what it last reported.
final class AnnotatedWebView: NSView {
    private let page: BrowserPage
    private weak var reader: WebReader?
    let notes: NoteLayer
    private var paper = CGRect.zero
    private var spots: [PageMarks.Spot] = []
    /// Kept while the pane has the same width: making room for a note moves the words, which must not send it across.
    private var sides: [HighlightKeeper.Mark.ID: NoteGeometry.Side] = [:]
    private var laidOutWidth: CGFloat = 0
    private var gutters: (left: CGFloat, right: CGFloat) = (0, 0)
    /// Behind the notes, in the page's own colour, so the page seems to have wide margins.
    private let margins = (left: PassingView(), right: PassingView())
    private var clickAway: Any?
    private var colouring: NSKeyValueObservation?

    var topInset: CGFloat = 0 { didSet { if topInset != oldValue { inset() } } }

    init(page: BrowserPage, reader: WebReader) {
        self.page = page
        self.reader = reader
        notes = NoteLayer(reader: reader)
        super.init(frame: .zero)
        page.webView.alphaValue = 0
        addSubview(page.webView)
        for margin in [margins.left, margins.right] {
            margin.wantsLayer = true
            addSubview(margin)
        }
        addSubview(notes)
        colouring = (page.webView as WKWebView).observe(\.underPageBackgroundColor, options: .initial) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.colour() }
        }
        notes.scroll = { [weak page] in page?.webView.scrollWheel(with: $0) }
        notes.pages = { [weak page] in page?.webView }
        notes.rearrange = { [weak self] in self?.arrangeNotes() }
        page.webView.addToMenu = { [weak self] menu in
            guard let self, self.reader?.canHighlight == true else { return }
            highlightMenu.add(to: menu)
        }
        page.events = BrowserPage.Events(
            clicked: { [weak reader] id in
                if let id { reader?.openNote(id) } else { reader?.closeNote(save: true) }
            },
            pointed: { [weak self] in self?.notes.hovered = $0 },
            selected: { [weak reader] isSelected, box in
                reader?.hasSelection = isSelected
                reader?.selectionBox = box
            },
            laidOut: { [weak self] paper, spots in
                self?.paper = paper
                self?.spots = spots
                self?.refit()
                self?.arrangeNotes()
            },
            left: { [weak self] in
                self?.sides = [:]
                self?.reader?.pageLeft()
            })
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    private lazy var highlightMenu = HighlightMenu { [weak self] in self?.reader?.highlightSelection($0, note: $1) }

    override func layout() {
        super.layout()
        page.webView.frame = bounds
        placeMargins()
        if bounds.width != laidOutWidth {
            laidOutWidth = bounds.width
            sides = [:]
            refit()
        }
        arrangeNotes()
    }

    func update(_ items: [PageMarks.Item], openID: HighlightKeeper.Mark.ID?) {
        page.items = items
        page.openID = openID
        refit()
        arrangeNotes()
        watchClicks()
    }

    // MARK: Room for the notes

    /// Makes the page narrower where there are notes. Not while one is open, which would move the words under the reader.
    private func refit() {
        guard let reader, reader.openID == nil, bounds.width > 0 else { return }
        let noted = Set(reader.marks.filter { reader.cardNote(of: $0) != nil }.map(\.id))
        var counts: [NoteGeometry.Side: Int] = [:]
        for spot in spots where noted.contains(spot.id) { counts[side(of: spot), default: 0] += 1 }
        let wanted = NoteGeometry.gutters(width: bounds.width, notes: counts)
        guard wanted != gutters else { return }
        gutters = wanted
        inset()
    }

    private func inset() {
        page.webView.obscuredContentInsets = NSEdgeInsets(top: topInset, left: gutters.left, bottom: 0, right: gutters.right)
        placeMargins()
    }

    private func placeMargins() {
        margins.left.frame = CGRect(x: 0, y: 0, width: gutters.left, height: bounds.height)
        margins.right.frame = CGRect(x: bounds.width - gutters.right, y: 0, width: gutters.right, height: bounds.height)
        colour()
    }

    private func colour() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let colour = page.webView.underPageBackgroundColor.cgColor
            for margin in [margins.left, margins.right] { margin.layer?.backgroundColor = colour }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        colour()
    }

    private func side(of spot: PageMarks.Spot) -> NoteGeometry.Side {
        if let side = sides[spot.id] { return side }
        let side = NoteGeometry.side(of: spot.lines.reduce(.null) { $0.union($1) }, page: paper)
        sides[spot.id] = side
        return side
    }

    // MARK: Notes

    /// Puts each note beside its mark, for what is in view and a screen either way.
    func arrangeNotes() {
        guard let reader else { return }
        // Clear of a scroll bar that takes room of its own.
        let free = gutters.right > 0 || paper.isEmpty ? bounds.width : min(bounds.width, paper.maxX)
        notes.frame = CGRect(x: 0, y: 0, width: free, height: bounds.height)
        let near = bounds.insetBy(dx: 0, dy: -bounds.height)
        let marks = Dictionary(reader.marks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var placed: [(first: CGRect, spot: NoteSpot)] = []
        for spot in spots {
            guard let mark = marks[spot.id], let first = spot.lines.first else { continue }
            let note = reader.cardNote(of: mark)
            let isOpen = mark.id == reader.openID
            guard isOpen || note != nil && spot.lines.contains(where: near.intersects) else { continue }
            let side = side(of: spot)
            guard let line = NoteGeometry.joinLine(spot.lines, side: side) else { continue }
            // The page dots under its own marks.
            placed.append((first, NoteSpot(mark: mark, note: note ?? "", side: side, line: line, page: paper, scale: 1,
                                           underlined: [], isLightText: spot.isLight, fillsMargins: true)))
        }
        notes.arrange(placed.sorted { ($0.first.minY, $0.first.minX) < ($1.first.minY, $1.first.minX) }.map(\.spot))
        let next = notes.arranged.first
        if page.webView.nextKeyView !== next { page.webView.nextKeyView = next }
    }

    /// While a note is open, a press elsewhere in the window saves and closes it. The page tells of clicks on it.
    private func watchClicks() {
        if reader?.openID == nil {
            stopWatching()
        } else if clickAway == nil {
            clickAway = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                self?.pressed(event)
                return event
            }
        }
    }

    private func stopWatching() {
        if let clickAway { NSEvent.removeMonitor(clickAway) }
        clickAway = nil
    }

    func pressed(_ event: NSEvent) {
        guard let window, event.window === window,
              let hit = window.contentView?.superview?.hitTest(event.locationInWindow),
              !hit.isDescendant(of: self) else { return }
        reader?.closeNote(save: true)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopWatching() }
    }
}

/// Takes no mouse: a scroll beside the page is the page's.
private final class PassingView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
