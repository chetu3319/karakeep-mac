import CoreGraphics

/// Where notes go beside a PDF's pages. Plain arithmetic: nothing here knows about views.
enum NoteGeometry {
    enum Side: Equatable, CaseIterable { case left, right }

    static let widestCard: CGFloat = 200
    static let narrowestCard: CGFloat = 150
    /// Between a page and its cards, for the line to turn in; and past the cards.
    static let gap: CGFloat = 16
    static let edge: CGFloat = 8
    static let marker = CGSize(width: 18, height: 16)
    /// PDFKit's own margin beside a page, in the page's points.
    static let margin: CGFloat = 4
    /// Below this share of plain fit-to-width, a page is too small to read beside cards.
    static let smallestShare: CGFloat = 0.7

    /// The nearer edge. A tie, or within a twentieth of the page of one, goes right. Both in the page's display space.
    static func side(of box: CGRect, page: CGRect) -> Side {
        box.minX - page.minX < page.maxX - box.maxX - 0.05 * page.width ? .left : .right
    }

    /// The line that reaches furthest towards `side`; the first of those that do.
    static func joinLine(_ lines: [CGRect], side: Side) -> CGRect? {
        lines.min { side == .right ? $0.maxX > $1.maxX : $0.minX < $1.minX }
    }

    struct Fit: Equatable {
        var scale: CGFloat
        /// Room kept beside the page, in view points; zero for none.
        var left: CGFloat
        var right: CGFloat
    }

    /// The scale that leaves room for cards on `sides`: narrower cards before a smaller page, and only room for
    /// markers when cards would make the page too small.
    static func fit(width: CGFloat, page: CGFloat, sides: Set<Side>) -> Fit {
        let plain = width / (page + 2 * margin)
        guard !sides.isEmpty else { return Fit(scale: plain, left: 0, right: 0) }
        let count = CGFloat(sides.count)
        let paper = page + margin * (2 - count)
        func fit(_ gutter: CGFloat, _ scale: CGFloat) -> Fit {
            Fit(scale: scale, left: sides.contains(.left) ? gutter : 0, right: sides.contains(.right) ? gutter : 0)
        }
        let full = gap + widestCard + edge
        let scale = (width - count * full) / paper
        if scale >= smallestShare * plain { return fit(full, scale) }
        let card = (width - smallestShare * plain * paper) / count - gap - edge
        if card >= narrowestCard { return fit(gap + card + edge, smallestShare * plain) }
        let small = marker.width + edge
        return fit(small, (width - count * small) / paper)
    }

    /// How wide a card can be with `room` between a page and the edge of the view; nil for only a marker.
    static func cardWidth(room: CGFloat) -> CGFloat? {
        let width = min(widestCard, (room - gap - edge).rounded(.down))
        // A point short is rounding, not a narrow pane.
        return width >= narrowestCard - 1 ? width : nil
    }

    /// Tops for things in a column, in reading order, each as near its `want` as the others allow. They move down
    /// rather than overlap; the `pinned` one stays put, and those before it move up.
    static func stack(_ items: [(want: CGFloat, height: CGFloat)], spacing: CGFloat, pinned: Int?) -> [CGFloat] {
        var tops = items.map(\.want)
        let first = pinned ?? 0
        for index in stride(from: first - 1, through: 0, by: -1) {
            tops[index] = min(tops[index], tops[index + 1] - spacing - items[index].height)
        }
        for index in items.indices.dropFirst(first + 1) {
            tops[index] = max(tops[index], tops[index - 1] + items[index - 1].height + spacing)
        }
        return tops
    }

    /// From the underline of `line` out to `end`, counting down from the top: what crosses the page, and what is
    /// past its edge. It runs level, under the words, and turns only off the page or short of `end`. `drop` is how
    /// far under the line's box the underline is.
    static func connector(side: Side, line: CGRect, page: CGRect, to end: CGPoint, drop: CGFloat = 1)
        -> (onPage: [CGPoint], off: [CGPoint]) {
        let start = CGPoint(x: side == .right ? line.maxX : line.minX, y: line.maxY + drop)
        var end = end
        // A small step is only rounding or a short move down: what it goes to is tall enough to meet it level.
        if abs(end.y - start.y) <= 6 { end.y = start.y }
        let pageEdge = side == .right ? page.maxX : page.minX
        let outside = side == .right ? end.x > pageEdge : end.x < pageEdge
        let turn = outside ? (pageEdge + end.x) / 2 : end.x + (side == .right ? -gap : gap) / 2
        let bends = [CGPoint(x: turn, y: start.y), CGPoint(x: turn, y: end.y), end]
        guard outside else { return ([start] + bends, []) }
        let crossing = CGPoint(x: pageEdge, y: start.y)
        return ([start, crossing], [crossing] + bends)
    }
}
