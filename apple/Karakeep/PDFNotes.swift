#if os(macOS)
import AppKit
import KarakeepKit
import SwiftUI

// The notes over the pages: a dot for each and the one looked at, or beside them, a card or a marker for each and the dotted line
// to its highlight.

/// A noted highlight as it lies on screen now, in the layer's coordinates, from the top left.
struct NoteSpot {
    let mark: HighlightKeeper.Mark
    let note: String
    let side: NoteGeometry.Side
    /// The line of the highlight that the dots carry on from.
    let line: CGRect
    let page: CGRect
    /// View points to a page point: the dots are as large on screen as the page makes them.
    let scale: CGFloat
    /// Every line of a noted highlight, to dot under.
    let underlined: [CGRect]
    /// Every line of it, in order. Its dot goes at the end of the last.
    let lines: [CGRect]
}

/// Over the pages. It takes the mouse only where a card or marker is, so text is selected and scrolled as before.
final class NoteLayer: NSView {
    private weak var reader: HighlightKeeper?
    private var views: [NoteView.Key: NoteView] = [:]
    private var lines: [(onPage: [CGPoint], off: [CGPoint], id: HighlightKeeper.Mark.ID, scale: CGFloat, origin: CGFloat)] = []
    var scroll: (NSEvent) -> Void = { _ in }
    /// Where Tab goes after the last note.
    var pages: () -> NSView? = { nil }
    var rearrange: () -> Void = {}
    /// Cards beside the pages, rather than dots on them.
    var isBeside = false
    /// The pages are dark, so what crosses them is drawn light.
    var isOnDark = false {
        didSet { if isOnDark != oldValue { needsDisplay = true } }
    }
    /// The note looked at, when there are dots.
    let overlay: NoteOverlay

    var hovered: HighlightKeeper.Mark.ID? {
        didSet {
            if hovered != oldValue { needsDisplay = true }
            if !isBeside { overlay.pointed(at: hovered) }
        }
    }

    init(reader: HighlightKeeper) {
        self.reader = reader
        overlay = NoteOverlay(reader: reader)
        super.init(frame: .zero)
        clipsToBounds = true
        addSubview(overlay)
        overlay.scroll = { [weak self] in self?.scroll($0) }
        overlay.changed = { [weak self] in self?.rearrange() }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    // What a card doesn't use must not reach the page underneath.
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) { scroll(event) }

    /// The cards and markers on screen, in reading order.
    private(set) var arranged: [NoteView] = []

    /// `spots` in reading order.
    func arrange(_ spots: [NoteSpot]) {
        guard let reader else { return }
        guard isBeside else { return arrangeDots(spots) }
        overlay.show(at: [], in: bounds, topInset: 0, page: pages())
        struct Item {
            let spot: NoteSpot
            let view: NoteView
            let size: CGSize
            /// From its top to where the line arrives.
            let attach: CGFloat
            let x: CGFloat
        }
        var kept: [NoteView.Key: NoteView] = [:]
        var columns: [NoteGeometry.Side: [Item]] = [:]
        var over: (spot: NoteSpot, width: CGFloat)?
        for spot in spots {
            let chosen = spot.mark.id == reader.openID
            let right = spot.side == .right
            let room = right ? bounds.width - spot.page.maxX : spot.page.minX
            let card = NoteGeometry.cardWidth(room: room)
            let view: NoteView
            let size: CGSize
            let x: CGFloat
            if let width = card {
                view = self.view(for: spot, as: chosen ? .editor : .card, width: width, into: &kept)
                size = CGSize(width: width, height: view.height)
                x = right ? spot.page.maxX + NoteGeometry.gap : spot.page.minX - NoteGeometry.gap - width
            } else {
                size = NoteGeometry.marker
                view = self.view(for: spot, as: .marker, width: size.width, into: &kept)
                // At the page's edge, or the view's when zoomed past that.
                x = right ? min(spot.page.maxX + NoteGeometry.margin, bounds.width - size.width - NoteGeometry.margin)
                    : max(spot.page.minX - NoteGeometry.margin - size.width, NoteGeometry.margin)
                if chosen { over = (spot, min(240, bounds.width - 2 * NoteGeometry.edge)) }
            }
            columns[spot.side, default: []].append(Item(spot: spot, view: view, size: size,
                                                        attach: card == nil ? 12 : 14, x: x))
        }

        lines = []
        for (side, items) in columns {
            let markers = items.allSatisfy { $0.view.key.kind == .marker }
            let tops = NoteGeometry.stack(items.map { ($0.spot.line.maxY + $0.spot.scale - $0.attach, $0.size.height) },
                                          spacing: markers ? 2 : Metrics.space2,
                                          pinned: items.firstIndex { $0.view.key.kind == .editor })
            for (item, top) in zip(items, tops) {
                item.view.frame = CGRect(origin: CGPoint(x: item.x.rounded(), y: top.rounded()), size: item.size)
                let end = CGPoint(x: side == .right ? item.view.frame.minX : item.view.frame.maxX,
                                  y: item.view.frame.minY + item.attach)
                let path = NoteGeometry.connector(side: side, line: item.spot.line, page: item.spot.page, to: end,
                                                  drop: item.spot.scale)
                let spot = item.spot
                var onPage = path.onPage
                for line in spot.underlined {
                    let y = line.maxY + spot.scale
                    let ends = [CGPoint(x: line.minX, y: y), CGPoint(x: line.maxX, y: y)]
                    // The joined line's dots and those leading off it are one stroke, so they keep step.
                    if line == spot.line {
                        onPage.insert(side == .right ? ends[0] : ends[1], at: 0)
                    } else {
                        lines.append((ends, [], spot.mark.id, spot.scale, spot.page.minX))
                    }
                }
                lines.append((onPage, path.off, spot.mark.id, spot.scale, spot.page.minX))
            }
        }

        // No room beside: the note opens over the page, under its marker or else above it.
        if let (spot, width) = over, let marker = kept[NoteView.Key(id: spot.mark.id, kind: .marker)] {
            let view = self.view(for: spot, as: .editor, width: width, floating: true, into: &kept)
            let height = view.height
            var x = spot.side == .right ? marker.frame.maxX - width : marker.frame.minX
            x = max(NoteGeometry.edge, min(x, bounds.width - width - NoteGeometry.edge))
            var y = marker.frame.maxY + Metrics.space1
            if y + height > bounds.height, marker.frame.minY - Metrics.space1 - height > safeAreaInsets.top {
                y = marker.frame.minY - Metrics.space1 - height
            }
            view.frame = CGRect(x: x.rounded(), y: y.rounded(), width: width, height: height)
            // Above the other markers.
            addSubview(view)
        }

        keep(kept, for: spots)
    }

    /// A dot at the upper corner where each noted mark ends, above the words rather than on them, and the note looked at.
    private func arrangeDots(_ spots: [NoteSpot]) {
        lines = []
        var kept: [NoteView.Key: NoteView] = [:]
        var taken: [CGRect] = []
        for spot in spots where !spot.note.isEmpty {
            guard let end = spot.lines.last else { continue }
            let dot = NoteGeometry.dot(after: end, page: spot.page, taken: taken)
            taken.append(dot)
            let view = view(for: spot, as: .dot, width: dot.width, into: &kept)
            view.frame = dot.insetBy(dx: -NoteGeometry.dotSlack, dy: -NoteGeometry.dotSlack)
        }
        keep(kept, for: spots)
        overlay.show(at: spots.first { $0.mark.id == overlay.wantedID }?.lines ?? [], in: bounds, topInset: safeAreaInsets.top,
                     page: pages())
    }

    /// Lets go of the views no longer wanted, and puts the rest in order for the Tab key.
    private func keep(_ kept: [NoteView.Key: NoteView], for spots: [NoteSpot]) {
        for (key, view) in views where kept[key] == nil {
            // A card going while typed in would leave the window with no one to type to.
            if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: view) {
                window?.makeFirstResponder(superview)
            }
            view.removeFromSuperview()
        }
        views = kept
        arranged = spots.compactMap { spot in
            [.editor, .card, .marker, .dot].lazy.compactMap { kept[NoteView.Key(id: spot.mark.id, kind: $0)] }.first
        }
        // Tab goes through the notes as they are read, then back to the pages.
        let chain = arranged + [pages()].compactMap { $0 }
        for (view, next) in zip(chain, chain.dropFirst()) where view.nextKeyView !== next { view.nextKeyView = next }
        needsDisplay = true
    }

    private func view(for spot: NoteSpot, as kind: NoteView.Kind, width: CGFloat, floating: Bool = false,
                      into kept: inout [NoteView.Key: NoteView]) -> NoteView {
        let key = NoteView.Key(id: spot.mark.id, kind: kind)
        let view = views[key] ?? NoteView(key: key)
        if view.superview == nil { addSubview(view, positioned: .below, relativeTo: overlay) }
        kept[key] = view
        view.open = { [weak self] in
            self?.reader?.openNote(key.id)
            self?.rearrange()
        }
        view.hover = { [weak self] inside in self?.hovered = inside ? key.id : nil }
        let shown = NoteView.Shown(note: spot.note, color: spot.mark.color, side: spot.side, width: width,
                                   failed: spot.mark.failure != nil, pending: spot.mark.isPending,
                                   floating: floating, quote: spot.mark.text,
                                   isStrong: kind == .dot && spot.mark.id == overlay.wantedID)
        guard view.shown != shown, let reader else { return view }
        view.show(shown, reader: reader) { [weak self] in self?.rearrange() }
        return view
    }

    override func draw(_ dirtyRect: NSRect) {
        func isStrong(_ id: HighlightKeeper.Mark.ID) -> Bool { id == hovered || id == reader?.openID }
        // The one pointed at or open lies on top.
        for line in lines.filter({ !isStrong($0.id) }) + lines.filter({ isStrong($0.id) }) {
            let strong = isStrong(line.id)
            // As the page is, which may keep its own colours in dark mode.
            let token = strong ? "ink" : "ink-muted"
            let value = Palette.tokens[token].flatMap { Palette.parse(isOnDark ? $0.dark : $0.light) }
            let onPage = value.map {
                NSColor(srgbRed: $0.red / 255, green: $0.green / 255, blue: $0.blue / 255, alpha: $0.alpha)
            } ?? .black
            let weight = line.scale * (strong ? 1.3 : 1)
            stroke(line.onPage, onPage, scale: line.scale, weight: weight, origin: line.origin)
            stroke(line.off, NSColor(strong ? Color.kk.ink : Color.kk.inkMuted), scale: line.scale, weight: weight,
                   origin: line.origin)
        }
    }

    /// Dots are counted from the page's edge, so lines that run along each other land on the same ones.
    private func stroke(_ points: [CGPoint], _ color: NSColor, scale: CGFloat, weight: CGFloat, origin: CGFloat) {
        guard let first = points.first else { return }
        let path = NSBezierPath()
        path.move(to: first)
        for point in points.dropFirst() { path.line(to: point) }
        path.lineWidth = Dots.note.dotSize * weight
        path.lineCapStyle = .round
        let dash = Dots.note.style.dash.map { $0 * scale }
        let pitch = Dots.note.pitch * scale
        var phase = (first.x - origin).truncatingRemainder(dividingBy: pitch)
        if points.count > 1, points[1].x < first.x { phase = -phase }
        path.setLineDash(dash, count: dash.count, phase: phase < 0 ? phase + pitch : phase)
        color.setStroke()
        path.stroke()
    }
}

/// One card, marker, dot or open note. Closed, it is a button; open, its controls are.
final class NoteView: NSView {
    enum Kind: Hashable { case card, marker, dot, editor }
    struct Key: Hashable {
        let id: HighlightKeeper.Mark.ID
        let kind: Kind
    }
    /// All that changes how it looks, so it is made again only for that.
    struct Shown: Equatable {
        let note: String
        let color: HighlightColor
        let side: NoteGeometry.Side
        let width: CGFloat
        let failed: Bool
        let pending: Bool
        let floating: Bool
        let quote: String?
        /// A dot whose note shows.
        let isStrong: Bool
    }

    let key: Key
    private(set) var shown: Shown?
    private var host: NSHostingView<AnyView>?
    private var measured: CGFloat = 0
    var open: () -> Void = {}
    var hover: (Bool) -> Void = { _ in }

    init(key: Key) {
        self.key = key
        super.init(frame: .zero)
        if key.kind != .editor {
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    /// An open note grows as it is typed in; a closed one is measured once.
    var height: CGFloat {
        if key.kind == .editor, let host { measured = host.fittingSize.height }
        return measured
    }

    func show(_ shown: Shown, reader: HighlightKeeper, resized: @escaping () -> Void) {
        self.shown = shown
        let content: AnyView = switch key.kind {
        case .card: AnyView(NoteCard(shown: shown))
        case .marker: AnyView(NoteMarker(shown: shown))
        case .dot: AnyView(NoteDot(shown: shown))
        case .editor: AnyView(NoteEditor(reader: reader, id: key.id, width: shown.width, floating: shown.floating,
                                         resized: resized))
        }
        if let host {
            host.rootView = content
        } else {
            let host = NSHostingView(rootView: content)
            host.sizingOptions = [.intrinsicContentSize]
            // Near the window's toolbar it would otherwise move its contents down.
            host.safeAreaRegions = []
            host.autoresizingMask = [.width, .height]
            host.frame = bounds
            addSubview(host)
            self.host = host
        }
        measured = host?.fittingSize.height ?? 0
        if key.kind != .editor {
            let words = shown.quote?.split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: " ") ?? ""
            setAccessibilityLabel("Note on '\(words)'")
            setAccessibilityValue(shown.failed ? "\(shown.note), not saved" : shown.note)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return key.kind == .editor || hit == nil ? hit : self
    }

    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }

    override func mouseDown(with event: NSEvent) {
        if key.kind == .editor { super.mouseDown(with: event) } else { open() }
    }

    override func accessibilityPerformPress() -> Bool {
        open()
        return true
    }

    override var acceptsFirstResponder: Bool { key.kind != .editor }
    override var canBecomeKeyView: Bool { key.kind != .editor && !isHiddenOrHasHiddenAncestor }

    override func keyDown(with event: NSEvent) {
        // Space and Return press it, as any button, and Tab moves along.
        switch event.keyCode {
        case 36, 49, 76 where key.kind != .editor: open()
        case 48 where event.modifierFlags.contains(.shift): window?.selectKeyView(preceding: self)
        case 48: window?.selectKeyView(following: self)
        default: super.keyDown(with: event)
        }
    }

    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: Metrics.radiusSm, yRadius: Metrics.radiusSm).fill() }
    override var focusRingMaskBounds: NSRect { bounds }
}

/// Paper, a hairline, and the highlight's colour on the edge its line arrives at.
private struct CardFace: ViewModifier {
    let color: HighlightColor
    let side: NoteGeometry.Side
    var pending = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusSm)
        content
            .background(Color.kk.paperRaised)
            .overlay(alignment: side == .right ? .leading : .trailing) { Swatch.shade(color).frame(width: 4) }
            .clipShape(shape)
            .overlay {
                // Dashed until the server has it, as its mark is.
                if pending {
                    shape.strokeBorder(Color.kk.inkMuted, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                } else {
                    shape.strokeBorder(Color.kk.hairline, lineWidth: 1)
                }
            }
    }
}

private struct NoteCard: View {
    let shown: NoteView.Shown

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space1) {
            Text(verbatim: shown.note)
                .font(.kk.callout)
                .foregroundStyle(Color.kk.ink)
                .lineLimit(4)
            if shown.failed {
                Text("Not saved")
                    .font(.kk.caption)
                    .foregroundStyle(Color.kk.signal)
            }
        }
        .padding(.horizontal, Metrics.space3)
        .padding(.vertical, Metrics.space2)
        .frame(width: shown.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(CardFace(color: shown.color, side: shown.side, pending: shown.pending))
    }
}

/// The same on a light page and a dark one, as the dots on a web page are.
private struct NoteDot: View {
    let shown: NoteView.Shown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(Color(nsColor: MarkAnnotation.shade("mark-\(shown.color.rawValue)")))
            .overlay { Circle().fill(Color(nsColor: MarkAnnotation.shade("ink"))).padding(shown.width / 4) }
            .frame(width: shown.width, height: shown.width)
            .scaleEffect(shown.isStrong ? 1.35 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: shown.isStrong)
            .padding(NoteGeometry.dotSlack)
    }
}

/// Where there is no room for a card.
private struct NoteMarker: View {
    let shown: NoteView.Shown

    var body: some View {
        Image(systemName: shown.failed ? "exclamationmark" : "text.alignleft")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(shown.failed ? Color.kk.signal : Color.kk.ink)
            .frame(width: NoteGeometry.marker.width, height: NoteGeometry.marker.height)
            .modifier(CardFace(color: shown.color, side: shown.side, pending: shown.pending))
    }
}

/// A highlight's colours, note and Delete, in the card's place.
struct NoteEditor: View {
    let reader: HighlightKeeper
    let id: HighlightKeeper.Mark.ID
    let width: CGFloat
    /// Over the page, where the card has none of the margin to itself.
    let floating: Bool
    let resized: () -> Void
    @FocusState private var typing: Bool

    var body: some View {
        if let mark = reader.marks.first(where: { $0.id == id }) {
            // Only its own note: a card on its way out must not write into the next one's.
            let text = Binding(get: { reader.openID == id ? reader.draft : mark.note ?? "" },
                               set: { if reader.openID == id { reader.draft = $0 } })
            let shape = RoundedRectangle(cornerRadius: Metrics.radiusSm)
            VStack(alignment: .leading, spacing: Metrics.space2) {
                HStack(spacing: Metrics.space1) {
                    ForEach(HighlightColor.allCases, id: \.self) { color in
                        Swatch(color: color, label: color.rawValue.capitalized, chosen: mark.color == color) {
                            reader.setColor(color, of: id)
                        }
                    }
                }
                field(text)
                if let failure = mark.failure {
                    FailureLine(failure: failure, retry: {
                        // With the text as it now is.
                        reader.saveNote()
                        reader.retry(id)
                    }, discard: { reader.discard(id) })
                }
                HStack {
                    Button("Delete", systemImage: "trash", role: .destructive) { reader.delete(id) }
                        .labelStyle(.iconOnly)
                        .help("Delete")
                    Spacer()
                    Button("Save") { reader.saveNote() }
                        .keyboardShortcut(.return, modifiers: .command)
                        .buttonStyle(KeyButtonStyle(prominent: true))
                }
                // Drawn here, as the toolbar's Note is.
                .buttonStyle(KeyButtonStyle())
                .controlSize(.small)
            }
            .padding(Metrics.space2)
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color.kk.paperRaised, in: shape)
            .overlay { shape.strokeBorder(Color.kk.inkMuted, lineWidth: 1) }
            // Only over the page does it float.
            .shadow(color: .black.opacity(floating ? 0.16 : 0), radius: floating ? 14 : 0, y: floating ? 10 : 0)
            // Escape reaches this before the text field, and leaves the note as it was.
            .background {
                Button("Discard changes") { reader.closeNote(save: false) }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { _ in Task { resized() } }
            .onAppear { typing = true }
        }
    }

    /// As tall as what is in it, within reason; past that it scrolls.
    private func field(_ text: Binding<String>) -> some View {
        Text(verbatim: text.wrappedValue + " ")
            .font(.kk.callout)
            .padding(.horizontal, Metrics.space2)
            .padding(.vertical, Metrics.space1)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .frame(maxHeight: 180, alignment: .top)
            .overlay {
                TextEditor(text: text)
                    .font(.kk.callout)
                    .focused($typing)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 3)
                    .padding(.vertical, Metrics.space1)
                    .accessibilityLabel("Note")
            }
            .overlay(alignment: .topLeading) {
                if text.wrappedValue.isEmpty {
                    Text("Add a note")
                        .font(.kk.callout)
                        .foregroundStyle(Color.kk.inkMuted)
                        .padding(.horizontal, Metrics.space2)
                        .padding(.vertical, Metrics.space1)
                        .allowsHitTesting(false)
                }
            }
            .background(Color.kk.paperSunk, in: RoundedRectangle(cornerRadius: Metrics.radiusSm))
    }
}
#endif
