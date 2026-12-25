import CoreGraphics

/// Where notes go on a PDF's pages or beside them. Plain arithmetic: nothing here knows about views.
enum NoteGeometry {
    enum Side: Equatable, CaseIterable { case left, right }

    static let widestCard: CGFloat = 200
    static let narrowestCard: CGFloat = 150
    /// Between a page and its cards, for the line to turn in; and past the cards.
    static let gap: CGFloat = 16
    static let edge: CGFloat = 8
    static let marker = CGSize(width: 18, height: 16)
    /// How much around a dot takes the mouse too.
    static let dotSlack: CGFloat = 4
    /// PDFKit's own margin beside a page, in the page's points.
    static let margin: CGFloat = 4
    /// Beside cards a page keeps this share of plain fit-to-width, or at least this scale, whichever asks less: a wide
    /// pane can spare more of its width and still be easy to read.
    static let smallestShare: CGFloat = 0.7
    static let readableScale: CGFloat = 0.85

    /// The nearer edge. A tie, or within a twentieth of the page of one, goes right. Both in the page's display space.
    static func side(of box: CGRect, page: CGRect) -> Side {
        box.minX - page.minX < page.maxX - box.maxX - 0.05 * page.width ? .left : .right
    }

    /// The line that reaches furthest towards `side`; the first of those that do.
    static func joinLine(_ lines: [CGRect], side: Side) -> CGRect? {
        lines.min { side == .right ? $0.maxX > $1.maxX : $0.minX < $1.minX }
    }

    /// The dot for a mark that ends with `line`: at its upper corner, on the page, and beside any dot there already. It is half
    /// as tall as the line, within reason, to fit between the lines of close-set text.
    static func dot(after line: CGRect, page: CGRect, taken: [CGRect]) -> CGRect {
        let size = min(12, max(7, line.height / 2))
        var dot = CGRect(x: min(line.maxX + 2 - size / 2, page.maxX - size), y: max(line.minY - 1 - size / 2, page.minY),
                         width: size, height: size)
        while let other = taken.first(where: { $0.intersects(dot) }), other.maxX + size <= page.maxX { dot.origin.x = other.maxX }
        return dot
    }

    struct Fit: Equatable {
        var scale: CGFloat
        /// Room kept beside the page, in view points; zero for none.
        var left: CGFloat
        var right: CGFloat
    }

    /// The scale that leaves room for cards on the sides that have `notes`: narrower cards before a smaller page. When both
    /// sides would make the page too small, only the one with more notes gets cards; when even that would, neither does.
    /// A side without cards keeps room for markers.
    static func fit(width: CGFloat, page: CGFloat, notes: [Side: Int]) -> Fit {
        let plain = width / (page + 2 * margin)
        let sides = Set(notes.filter { $0.value > 0 }.keys)
        guard !sides.isEmpty else { return Fit(scale: plain, left: 0, right: 0) }
        let paper = page + margin * CGFloat(2 - sides.count)
        let least = min(smallestShare * plain, readableScale)
        let small = marker.width + edge
        func fit(cards: Set<Side>, _ gutter: CGFloat, _ scale: CGFloat) -> Fit {
            func room(_ side: Side) -> CGFloat { cards.contains(side) ? gutter : sides.contains(side) ? small : 0 }
            return Fit(scale: scale, left: room(.left), right: room(.right))
        }
        let busier: Side = notes[.left, default: 0] > notes[.right, default: 0] ? .left : .right
        for cards in sides.count == 2 ? [sides, [busier]] : [sides] {
            let count = CGFloat(cards.count)
            let free = width - small * CGFloat(sides.count - cards.count)
            let full = gap + widestCard + edge
            let scale = (free - count * full) / paper
            if scale >= least { return fit(cards: cards, full, scale) }
            let card = (free - least * paper) / count - gap - edge
            if card >= narrowestCard { return fit(cards: cards, gap + card + edge, least) }
        }
        return fit(cards: [], 0, (width - CGFloat(sides.count) * small) / paper)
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
