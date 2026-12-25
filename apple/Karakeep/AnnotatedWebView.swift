import AppKit
import KarakeepKit
import SwiftUI

/// A page, and over it the one note being looked at. The page is never moved or made narrower for a note: a dot at the end of
/// the highlight stands for it. Pointing at the dot or the words shows the note, a click opens it to edit. The page is drawn in
/// another process, so where the words are is what it last reported.
final class AnnotatedWebView: NSView {
    private let page: BrowserPage
    private weak var reader: WebReader?
    let card = NoteOverlay()
    private var spot: PageMarks.Spot?
    /// The note shown because it is pointed at.
    private(set) var peekedID: HighlightKeeper.Mark.ID?
    private var pointing: Task<Void, Never>?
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
        super.init(frame: .zero)
        clipsToBounds = true
        page.webView.alphaValue = 0
        addSubview(page.webView)
        addSubview(card)
        card.scroll = { [weak page] in page?.webView.scrollWheel(with: $0) }
        card.resized = { [weak self] in self?.arrange() }
        card.pointed = { [weak self] inside in
            guard let self else { return }
            pointed(at: inside ? peekedID : nil)
        }
        card.pressed = { [weak self] in
            guard let self, let peekedID else { return }
            self.reader?.openNote(peekedID)
        }
        page.webView.addToMenu = { [weak self] menu in
            guard let self, self.reader?.canHighlight == true else { return }
            highlightMenu.add(to: menu)
        }
        page.events = BrowserPage.Events(
            clicked: { [weak reader] id in
                if let id { reader?.openNote(id) } else { reader?.closeNote(save: true) }
            },
            pointed: { [weak self] in self?.pointed(at: $0) },
            selected: { [weak reader] isSelected, box in
                reader?.hasSelection = isSelected
                reader?.selectionBox = box
            },
            laidOut: { [weak self] in
                self?.spot = $0
                self?.arrange()
            },
            left: { [weak self] in
                self?.peek(at: nil)
                self?.reader?.pageLeft()
            })
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    private lazy var highlightMenu = HighlightMenu { [weak self] in self?.reader?.highlightSelection($0, note: $1) }

    override func layout() {
        super.layout()
        page.webView.frame = bounds
        arrange()
    }

    func update(_ items: [PageMarks.Item], openID: HighlightKeeper.Mark.ID?) {
        page.items = items
        if openID != nil {
            pointing?.cancel()
            peekedID = nil
        }
        arrange()
        watchClicks()
    }

    // MARK: Pointing

    /// A moment's rest shows the note, and it stays for another after, long enough to reach it.
    func pointed(at id: HighlightKeeper.Mark.ID?) {
        pointing?.cancel()
        guard id != peekedID else { return }
        pointing = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(id == nil ? 300 : 180)) } catch { return }
            self?.peek(at: id)
        }
    }

    private func peek(at id: HighlightKeeper.Mark.ID?) {
        pointing?.cancel()
        let noted = reader?.marks.contains { $0.id == id && reader?.cardNote(of: $0) != nil } == true
        peekedID = noted && reader?.openID == nil ? id : nil
        arrange()
    }

    // MARK: The note

    private func arrange() {
        guard let reader else { return }
        let id = reader.openID ?? peekedID
        page.followedID = id
        guard let id, let mark = reader.marks.first(where: { $0.id == id }), let spot, spot.id == id else {
            // Whoever typed goes back to the page.
            if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: card) {
                window?.makeFirstResponder(page.webView)
            }
            return card.dismiss()
        }
        card.show(mark, isOpen: id == reader.openID, reader: reader, beside: spot.lines, in: bounds, topInset: topInset)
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
        pointing?.cancel()
    }
}

/// The note over the page: to read while pointed at, to edit once clicked. It goes where its words go.
final class NoteOverlay: NSView {
    struct Shown: Equatable {
        let id: HighlightKeeper.Mark.ID
        let isOpen: Bool
        /// Only of a note being read: the editor follows the reader by itself.
        let note: String?
        let color: HighlightColor?
        /// Where the dot is along the card, from which it grows.
        let from: UnitPoint
    }

    static let width: CGFloat = 264
    private static let gap: CGFloat = 8

    private(set) var shown: Shown?
    private var isBelow = true
    private var host: NSHostingView<AnyView>?
    var scroll: (NSEvent) -> Void = { _ in }
    var resized: () -> Void = {}
    var pointed: (Bool) -> Void = { _ in }
    var pressed: () -> Void = {}

    init() {
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    /// Under the last line, or over the first where there is more room, so the words themselves stay in sight. The choice holds
    /// for as long as the note shows, however the page is scrolled.
    func show(_ mark: HighlightKeeper.Mark, isOpen: Bool, reader: HighlightKeeper, beside lines: [CGRect], in pane: CGRect,
              topInset: CGFloat) {
        guard let first = lines.first, let last = lines.last else { return dismiss() }
        let width = min(Self.width, pane.width - 2 * Self.gap)
        let x = max(Self.gap, min(last.maxX - width / 2, pane.width - width - Self.gap)).rounded()
        let isNew = shown?.id != mark.id
        let from = isNew ? UnitPoint(x: min(max((last.maxX - x) / width, 0), 1), y: 0) : shown?.from ?? .top
        var next = Shown(id: mark.id, isOpen: isOpen, note: isOpen ? nil : reader.cardNote(of: mark),
                         color: isOpen ? nil : mark.color, from: from)
        if isNew || shown?.isOpen != isOpen || shown?.note != next.note || shown?.color != next.color {
            draw(next, mark: mark, reader: reader, width: width)
            let height = host?.fittingSize.height ?? 0
            if isNew {
                let below = pane.height - last.maxY, above = first.minY - topInset
                // An editor grows as it is typed in.
                isBelow = below >= height + 48 || below >= above
                if !isBelow {
                    next = Shown(id: next.id, isOpen: next.isOpen, note: next.note, color: next.color,
                                 from: UnitPoint(x: from.x, y: 1))
                    draw(next, mark: mark, reader: reader, width: width)
                }
            }
            shown = next
        }
        let height = host?.fittingSize.height ?? 0
        frame = CGRect(x: x, y: (isBelow ? last.maxY + Self.gap : first.minY - Self.gap - height).rounded(),
                       width: width, height: height)
        host?.frame = bounds
    }

    func dismiss() {
        guard shown != nil else { return }
        shown = nil
        host?.removeFromSuperview()
        host = nil
        frame = .zero
    }

    private func draw(_ shown: Shown, mark: HighlightKeeper.Mark, reader: HighlightKeeper, width: CGFloat) {
        let content = shown.isOpen
            ? AnyView(NoteEditor(reader: reader, id: mark.id, width: width, floating: true) { [weak self] in self?.resized() })
            : AnyView(NotePeek(note: shown.note ?? "", color: mark.color, failed: mark.failure != nil, width: width))
        // Growing from its dot is for arriving; from reading to editing it only changes.
        let root = AnyView(content.modifier(Arriving(from: shown.from)).id(mark.id))
        if let host {
            host.rootView = root
        } else {
            let host = NSHostingView(rootView: root)
            host.sizingOptions = [.intrinsicContentSize]
            // Near the window's toolbar it would otherwise move its contents down.
            host.safeAreaRegions = []
            addSubview(host)
            self.host = host
        }
        setAccessibilityElement(!shown.isOpen)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Note")
        setAccessibilityValue(shown.note)
    }

    // MARK: The mouse

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return shown?.isOpen == true || hit == nil ? hit : self
    }

    // What the card doesn't use must not reach the page underneath, but a scroll is the page's.
    override func mouseDown(with event: NSEvent) { if shown?.isOpen == false { pressed() } }
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) { scroll(event) }
    override func mouseEntered(with event: NSEvent) { pointed(true) }
    override func mouseExited(with event: NSEvent) { pointed(false) }

    override func accessibilityPerformPress() -> Bool {
        pressed()
        return true
    }
}

/// A note to read, in the editor's place and size, so a click only turns one into the other.
private struct NotePeek: View {
    let note: String
    let color: HighlightColor
    let failed: Bool
    let width: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusSm)
        VStack(alignment: .leading, spacing: Metrics.space1) {
            Text(verbatim: note)
                .font(.kk.callout)
                .foregroundStyle(Color.kk.ink)
                .lineLimit(12)
            if failed {
                Text("Not saved")
                    .font(.kk.caption)
                    .foregroundStyle(Color.kk.signal)
            }
        }
        .padding(.leading, Metrics.space4)
        .padding(.trailing, Metrics.space3)
        .padding(.vertical, Metrics.space3)
        .frame(width: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.kk.paperRaised)
        .overlay(alignment: .leading) { Swatch.shade(color).frame(width: 4) }
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.kk.hairline, lineWidth: 1) }
        .shadow(color: .black.opacity(0.16), radius: 14, y: 10)
    }
}

/// Grows out of the dot.
private struct Arriving: ViewModifier {
    let from: UnitPoint
    @State private var hasArrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(hasArrived || reduceMotion ? 1 : 0.85, anchor: from)
            .opacity(hasArrived ? 1 : 0)
            .onAppear { withAnimation(.snappy(duration: 0.18)) { hasArrived = true } }
    }
}
