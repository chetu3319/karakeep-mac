import KarakeepKit
import SwiftUI

/// Where the card goes: under the words, or over them where there is more room, so that they stay in sight.
struct CardPlace {
    enum Side { case below, above, pinned }

    let first: CGRect
    let last: CGRect
    let height: CGFloat
    let pane: CGSize
    let topInset: CGFloat

    static let gap: CGFloat = 8
    /// About the height it will have, so that it doesn't have to change sides when an answer comes.
    var usual: CGFloat = 260

    /// The most that there is room for on either side.
    var mostHeight: CGFloat { max(below, above) - 2 * Self.gap }

    private var below: CGFloat { pane.height - last.maxY }
    private var above: CGFloat { first.minY - topInset }

    var side: Side {
        let wanted = max(height, usual) + 2 * Self.gap
        if below >= wanted { return .below }
        if above >= wanted { return .above }
        let better = below >= above ? Side.below : .above
        return fits(better) ? better : .pinned
    }

    /// It stays where it was for as long as it fits there, and over its words only for as long as it must.
    func side(from old: Side?) -> Side {
        guard let old, old != .pinned, fits(old) else { return side }
        return old
    }

    func fits(_ side: Side) -> Bool {
        switch side {
        case .below: below >= height + 2 * Self.gap
        case .above: above >= height + 2 * Self.gap
        case .pinned: true
        }
    }

    func origin(side: Side, width: CGFloat) -> CGPoint {
        let x = max(Self.gap, min(last.maxX - width / 2, pane.width - width - Self.gap))
        let y = switch side {
        case .below: last.maxY + Self.gap
        case .above: first.minY - Self.gap - height
        // The words fill the pane: at its foot, for as long as they are there.
        case .pinned: max(min(pane.height - height - Self.gap, last.maxY + Self.gap), first.minY)
        }
        return CGPoint(x: x.rounded(), y: y.rounded())
    }
}

/// The open explanation or citation over the pages. It goes where its words go.
struct WordsCardOverlay: View {
    let reader: PDFReader
    let topInset: CGFloat
    var key = Explaining.key
    @State private var height: CGFloat = 0
    /// Kept for as long as it is open, however the pages are scrolled.
    @State private var side: CardPlace.Side?

    private static let width: CGFloat = 340

    private struct Opening: Hashable {
        let card: ObjectIdentifier
        let number: Int
    }

    var body: some View {
        let open = reader.openCard
        let opening = open.map { Opening(card: ObjectIdentifier($0), number: $0.opened) }
        GeometryReader { pane in
            if let open, let first = open.lines.first, let last = open.lines.last {
                let place = CardPlace(first: first, last: last, height: height, pane: pane.size, topInset: topInset,
                                      usual: open === reader.lookup ? CitationCard.usualHeight : 260)
                let side = side ?? place.side
                let width = min(Self.width, pane.size.width - 2 * CardPlace.gap)
                let origin = place.origin(side: side, width: width)
                Group {
                    if open === reader.lookup {
                        CitationCard(reader: reader, width: width, mostHeight: place.mostHeight)
                    } else {
                        ExplainCard(reader: reader, width: width)
                    }
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
                .modifier(Arriving(from: UnitPoint(x: min(max((last.maxX - origin.x) / width, 0), 1), y: side == .below ? 0 : 1)))
                .id(opening)
                .offset(x: origin.x, y: origin.y)
                .onChange(of: height, initial: true) {
                    // One that was over its words may fit beside them now.
                    if $1 > 0 { self.side = place.side(from: self.side) }
                }
                .onChange(of: CGRect(origin: origin, size: CGSize(width: width, height: height)), initial: true) { open.card = $1 }
            }
        }
        .onChange(of: opening) { side = nil }
        .onChange(of: key.saves) {
            // What there was no key for, or not a good one.
            if [.failed(.noKey), .failed(.keyRefused)].contains(reader.explainer.phase) { reader.explainer.retry() }
        }
    }
}

/// The paper and edge of a card over the pages, and how it is closed.
struct WordsCardFrame: ViewModifier {
    let label: String
    let width: CGFloat
    let edge: Color
    let dots: Dots
    let close: () -> Void

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusMd)
        content
            .buttonStyle(KeyButtonStyle())
            .controlSize(.small)
            .padding(Metrics.space4)
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            // The guide's `float`, of the card alone: around it all it would be the keys' too.
            .background { shape.fill(Color.kk.paperRaised).shadow(color: .black.opacity(0.16), radius: 14, y: 10) }
            .overlay { shape.strokeBorder(edge, style: dots.style) }
            .contentShape(shape)
            // What the keys don't use must not reach the page underneath.
            .onTapGesture {}
            .background {
                Button("Close", action: close)
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
            .accessibilityAction(.escape, close)
    }
}
