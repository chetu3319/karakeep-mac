#if os(macOS)
import AppKit
import KarakeepKit
import SwiftUI

/// The one note over a web page or a PDF: to read while its dot or its words are pointed at, to edit once clicked. It goes where
/// its words go.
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

    private weak var reader: HighlightKeeper?
    private(set) var shown: Shown?
    /// The note shown because it is pointed at.
    private var peekedID: HighlightKeeper.Mark.ID?
    /// What the pointer is on, whose note may not show yet.
    private var aimedID: HighlightKeeper.Mark.ID?
    private var pointing: Task<Void, Never>?
    private var isPointedAt = false
    private var isBelow = true
    private var host: NSHostingView<AnyView>?
    var scroll: (NSEvent) -> Void = { _ in }
    /// Another note is wanted, or this one has another size: `show` it where its words are.
    var changed: () -> Void = {}

    init(reader: HighlightKeeper) {
        self.reader = reader
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    // MARK: Which note

    /// The open note, or else the one pointed at.
    var wantedID: HighlightKeeper.Mark.ID? { reader?.openID ?? peekedID }

    /// A moment's rest shows the note, and it stays for another after, long enough to reach it.
    func pointed(at id: HighlightKeeper.Mark.ID?) {
        guard id != aimedID else { return }
        aimedID = id
        pointing?.cancel()
        guard id != peekedID else { return }
        pointing = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(id == nil ? 300 : 180)) } catch { return }
            guard let self, id != nil || !isPointedAt else { return }
            peek(at: id)
        }
    }

    /// On the note itself, or off it.
    func pointedAt(_ inside: Bool) {
        isPointedAt = inside
        pointed(at: inside ? peekedID : nil)
    }

    func peek(at id: HighlightKeeper.Mark.ID?) {
        pointing?.cancel()
        aimedID = id
        let isNoted = reader?.marks.contains { $0.id == id && reader?.cardNote(of: $0) != nil } == true
        peekedID = isNoted && reader?.openID == nil ? id : nil
        changed()
    }

    func press() {
        guard let peekedID else { return }
        reader?.openNote(peekedID)
    }

    // MARK: Showing it

    /// Shows the wanted note beside `lines`, its words in the pane, or none if they aren't there. `page` is typed to after it.
    func show(at lines: [CGRect], in pane: CGRect, topInset: CGFloat, page: NSView?) {
        if reader?.openID != nil { peekedID = nil }
        guard let reader, !lines.isEmpty, let mark = reader.marks.first(where: { $0.id == wantedID }) else {
            if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: self) {
                window?.makeFirstResponder(page)
            }
            return dismiss()
        }
        show(mark, isOpen: mark.id == reader.openID, reader: reader, beside: lines, in: pane, topInset: topInset)
    }

    /// Under the last line, or over the first where there is more room, so the words themselves stay in sight. The choice holds
    /// for as long as the note shows, however the page is scrolled.
    private func show(_ mark: HighlightKeeper.Mark, isOpen: Bool, reader: HighlightKeeper, beside lines: [CGRect], in pane: CGRect,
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

    private func dismiss() {
        guard shown != nil else { return }
        shown = nil
        isPointedAt = false
        host?.removeFromSuperview()
        host = nil
        frame = .zero
    }

    private func draw(_ shown: Shown, mark: HighlightKeeper.Mark, reader: HighlightKeeper, width: CGFloat) {
        let content = shown.isOpen
            ? AnyView(NoteEditor(reader: reader, id: mark.id, width: width, floating: true) { [weak self] in self?.changed() })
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
    override func mouseDown(with event: NSEvent) { if shown?.isOpen == false { press() } }
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) { scroll(event) }
    override func mouseEntered(with event: NSEvent) { pointedAt(true) }
    override func mouseExited(with event: NSEvent) { pointedAt(false) }

    override func accessibilityPerformPress() -> Bool {
        press()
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
#endif
