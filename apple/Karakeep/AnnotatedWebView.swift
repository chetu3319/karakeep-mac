#if os(macOS)
import AppKit
import KarakeepKit
import WebKit

/// A page, and over it the one note being looked at. The page is never moved or made narrower for a note: a dot at the end of
/// the highlight stands for it. Pointing at the dot or the words shows the note, a click opens it to edit. The page is drawn in
/// another process, so where the words are is what it last reported.
final class AnnotatedWebView: NSView {
    private let page: BrowserPage
    private weak var reader: WebReader?
    let card: NoteOverlay
    private var spot: PageMarks.Spot?
    private var clickAway: Any?

    /// How much of the top lies under the window's toolbar.
    var topInset: CGFloat = 0 {
        didSet {
            guard topInset != oldValue else { return }
            page.webView.obscuredContentInsets = NSEdgeInsets(top: topInset, left: 0, bottom: 0, right: 0)
        }
    }

    init(page: BrowserPage, reader: WebReader) {
        self.page = page
        self.reader = reader
        card = NoteOverlay(reader: reader)
        super.init(frame: .zero)
        clipsToBounds = true
        page.webView.alphaValue = 0
        addSubview(page.webView)
        addSubview(card)
        card.scroll = { [weak page] in page?.webView.scrollWheel(with: $0) }
        card.changed = { [weak self] in self?.arrange() }
        page.webView.addToMenu = { [weak self] menu in
            guard let self, self.reader?.canHighlight == true else { return }
            highlightMenu.add(to: menu)
        }
        page.events = BrowserPage.Events(
            clicked: { [weak reader] id in
                if let id { reader?.openNote(id) } else { reader?.closeNote(save: true) }
            },
            pointed: { [weak self] in self?.card.pointed(at: $0) },
            selected: { [weak reader] isSelected, box in
                reader?.hasSelection = isSelected
                reader?.selectionBox = box
            },
            laidOut: { [weak self] in
                self?.spot = $0
                self?.arrange()
            },
            left: { [weak self] in
                self?.card.peek(at: nil)
                self?.reader?.pageLeft()
            },
            sought: { [weak reader] in reader?.soughtEnded($0, found: $1) })
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    private lazy var highlightMenu = HighlightMenu(highlight: { [weak self] in self?.reader?.highlightSelection($0, note: $1) })

    override func layout() {
        super.layout()
        page.webView.frame = bounds
        arrange()
    }

    func update(_ items: [PageMarks.Item]) {
        page.items = items
        arrange()
        watchClicks()
    }

    // MARK: The note

    private func arrange() {
        page.followedID = card.wantedID
        card.show(at: spot.flatMap { $0.id == card.wantedID ? $0.lines : nil } ?? [], in: bounds, topInset: topInset,
                  page: page.webView)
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
        guard window == nil else { return }
        stopWatching()
        card.peek(at: nil)
    }
}
#endif
