#if os(iOS)
import KarakeepKit
import SwiftUI
import UIKit

/// The notes beside a PDF's pages on iPad: a card for each, or a marker where there is no room, and the dotted line to its
/// highlight. Touches go through it to the pages, which ask it what is where. What the Mac's `NoteLayer` is.
final class TouchNoteColumns: UIView {
    /// A noted highlight as it lies on screen now.
    struct Spot {
        let mark: HighlightKeeper.Mark
        /// Nil for a new one still being written.
        let note: String?
        let side: NoteGeometry.Side
        /// The line of the highlight that the dots carry on from.
        let line: CGRect
        let lines: [CGRect]
        let page: CGRect
        let scale: CGFloat
    }

    private var cards: [HighlightKeeper.Mark.ID: Card] = [:]
    private var strokes: [CAShapeLayer] = []
    private var used = 0

    /// `spots` in reading order. The answer is where the open one's card goes, if it has one: the editor is put there.
    func arrange(_ spots: [Spot], openID: HighlightKeeper.Mark.ID?, openHeight: CGFloat, isOnDark: Bool) -> NotePlace.Card? {
        struct Item {
            let spot: Spot
            let size: CGSize
            let x: CGFloat
            let isCard: Bool
        }
        var kept: [HighlightKeeper.Mark.ID: Card] = [:]
        var columns: [NoteGeometry.Side: [Item]] = [:]
        var open: NotePlace.Card?
        for spot in spots {
            let right = spot.side == .right
            let width = NoteGeometry.cardWidth(room: right ? bounds.width - spot.page.maxX : spot.page.minX)
            let view = cards[spot.mark.id] ?? Card()
            if view.superview == nil { addSubview(view) }
            kept[spot.mark.id] = view
            view.show(NoteFace(note: spot.note ?? "", color: spot.mark.color, side: spot.side,
                               width: width ?? NoteGeometry.marker.width, failed: spot.mark.failure != nil,
                               pending: spot.mark.isPending, floating: false, quote: spot.mark.text, isStrong: false),
                      isCard: width != nil)
            var size = view.size
            let x: CGFloat
            if let width {
                if spot.mark.id == openID, openHeight > 0 { size.height = openHeight }
                x = right ? spot.page.maxX + NoteGeometry.gap : spot.page.minX - NoteGeometry.gap - width
            } else {
                // At the page's edge, or the view's when zoomed past that.
                x = right ? min(spot.page.maxX + NoteGeometry.margin, bounds.width - size.width - NoteGeometry.margin)
                    : max(spot.page.minX - NoteGeometry.margin - size.width, NoteGeometry.margin)
            }
            columns[spot.side, default: []].append(Item(spot: spot, size: size, x: x, isCard: width != nil))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        used = 0
        for (side, items) in columns {
            let tops = NoteGeometry.stack(items.map { ($0.spot.line.maxY + $0.spot.scale - ($0.isCard ? 14 : 12), $0.size.height) },
                                          spacing: items.allSatisfy { !$0.isCard } ? 2 : Metrics.space2,
                                          pinned: items.firstIndex { $0.isCard && $0.spot.mark.id == openID })
            for (item, top) in zip(items, tops) {
                let spot = item.spot, isOpen = spot.mark.id == openID
                let frame = CGRect(origin: CGPoint(x: item.x.rounded(), y: top.rounded()), size: item.size)
                kept[spot.mark.id]?.frame = frame
                kept[spot.mark.id]?.isHidden = item.isCard && isOpen
                if item.isCard, isOpen { open = NotePlace.Card(frame: frame, side: side) }
                join(spot, to: CGPoint(x: side == .right ? frame.minX : frame.maxX, y: frame.minY + (item.isCard ? 14 : 12)),
                     isStrong: isOpen, isOnDark: isOnDark)
            }
        }
        for stroke in strokes[used...] { stroke.path = nil }
        CATransaction.commit()
        for (id, view) in cards where kept[id] == nil { view.removeFromSuperview() }
        cards = kept
        return open
    }

    /// The nearest within a finger's reach.
    func note(at point: CGPoint) -> HighlightKeeper.Mark.ID? {
        cards.filter { !$0.value.isHidden && $0.value.touchArea.contains(point) }
            .min { hypot($0.value.center.x - point.x, $0.value.center.y - point.y)
                < hypot($1.value.center.x - point.x, $1.value.center.y - point.y) }?.key
    }

    // MARK: Lines

    private func join(_ spot: Spot, to end: CGPoint, isStrong: Bool, isOnDark: Bool) {
        // As the page is, which may keep its own colours in dark mode.
        let onPage = MarkAnnotation.shade(isStrong ? "ink" : "ink-muted", isOnDark: isOnDark)
        let path = NoteGeometry.connector(side: spot.side, line: spot.line, page: spot.page, to: end, drop: spot.scale)
        var joined = path.onPage
        for line in spot.note == nil ? [] : spot.lines {
            let y = line.maxY + spot.scale
            let ends = [CGPoint(x: line.minX, y: y), CGPoint(x: line.maxX, y: y)]
            // The joined line's dots and those leading off it are one stroke, so they keep step.
            if line == spot.line { joined.insert(spot.side == .right ? ends[0] : ends[1], at: 0) } else {
                stroke(ends, onPage, spot, isStrong)
            }
        }
        stroke(joined, onPage, spot, isStrong)
        stroke(path.off, UIColor(isStrong ? Color.kk.ink : Color.kk.inkMuted).resolvedColor(with: traitCollection), spot, isStrong)
    }

    /// Dots are counted from the page's edge, so lines that run along each other land on the same ones.
    private func stroke(_ points: [CGPoint], _ color: UIColor, _ spot: Spot, _ isStrong: Bool) {
        guard let first = points.first else { return }
        if used == strokes.count {
            let new = CAShapeLayer()
            new.fillColor = nil
            new.lineCap = .round
            layer.insertSublayer(new, at: 0)
            strokes.append(new)
        }
        let stroke = strokes[used]
        used += 1
        let path = CGMutablePath()
        path.addLines(between: points)
        stroke.path = path
        stroke.strokeColor = color.cgColor
        stroke.lineWidth = Dots.note.dotSize * spot.scale * (isStrong ? 1.3 : 1)
        stroke.lineDashPattern = Dots.note.style.dash.map { NSNumber(value: $0 * spot.scale) }
        let pitch = Dots.note.pitch * spot.scale
        var phase = (first.x - spot.page.minX).truncatingRemainder(dividingBy: pitch)
        if points.count > 1, points[1].x < first.x { phase = -phase }
        stroke.lineDashPhase = phase < 0 ? phase + pitch : phase
    }

    // MARK: Cards

    /// One card or marker, measured once for each look.
    private final class Card: UIView {
        private var shown: (face: NoteFace, isCard: Bool)?
        private var content: (UIView & UIContentView)?
        private(set) var size = CGSize.zero

        func show(_ face: NoteFace, isCard: Bool) {
            guard shown?.face != face || shown?.isCard != isCard else { return }
            shown = (face, isCard)
            let configuration = UIHostingConfiguration {
                if isCard { MarginNote(shown: face) } else { NoteMarker(shown: face) }
            }.margins(.all, 0).minSize(width: 0, height: 0)
            if let content { content.configuration = configuration } else {
                let new = configuration.makeContentView()
                new.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                new.frame = bounds
                addSubview(new)
                content = new
            }
            let fitted = content?.systemLayoutSizeFitting(CGSize(width: face.width, height: 0), withHorizontalFittingPriority: .required,
                                                          verticalFittingPriority: .fittingSizeLevel)
            size = isCard ? CGSize(width: face.width, height: fitted?.height ?? 0) : NoteGeometry.marker
            isAccessibilityElement = true
            accessibilityTraits = .button
            let words = face.quote?.split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: " ") ?? ""
            accessibilityLabel = "Note on '\(words)'"
            accessibilityValue = face.failed ? "\(face.note), not saved" : face.note
        }

        /// A marker is smaller than a finger.
        var touchArea: CGRect { frame.insetBy(dx: min(0, (frame.width - 44) / 2), dy: min(0, (frame.height - 44) / 2)) }
    }
}
#endif
