#if os(iOS)
import KarakeepKit
import SwiftUI
import UIKit

/// Where the open note's words are in the pane, from its top left under the toolbar, and how to scroll it.
@Observable @MainActor
final class NotePlace {
    var lines: [CGRect] = []
    /// Where its card is beside a PDF's page, to be edited there.
    var card: Card?
    /// Of the open note, for the cards after it to make way.
    @ObservationIgnored var height: CGFloat = 0 {
        didSet { if height != oldValue { resized() } }
    }
    @ObservationIgnored var resized: () -> Void = {}
    @ObservationIgnored var scroll: (CGFloat) -> Void = { _ in }

    struct Card: Equatable {
        let frame: CGRect
        let side: NoteGeometry.Side
    }
}

/// The open note over a web page or a PDF. It goes where its words go, and stays clear of the keyboard.
struct TouchNote: View {
    let reader: HighlightKeeper
    let place: NotePlace
    @State private var height: CGFloat = 0
    /// Chosen as the note opens, and again when the keyboard comes or goes. Scrolling changes it only where the note would
    /// otherwise be held over its own words by the keyboard.
    @State private var isBelow = true
    /// The page is on its way to where the note fits under the words.
    @State private var isMakingRoom = false
    @State private var window = CGSize.zero

    private static let width: CGFloat = 304
    /// The four colours, each a finger's size.
    private static let narrowest: CGFloat = 180
    private static let gap: CGFloat = 8

    /// About how much of the window it takes, turned as the iPad is now.
    private var keyboard: CGFloat { window.height * (window.width > window.height ? 0.51 : 0.33) }

    private struct Occasion: Equatable {
        let id: HighlightKeeper.Mark.ID?
        let room: CGFloat
        let isMeasured: Bool
    }

    var body: some View {
        GeometryReader { pane in
            let top = pane.safeAreaInsets.top
            // Never under the keyboard, wherever the words are.
            let isTyping = pane.safeAreaInsets.bottom > 100
            if let id = reader.openID, let first = place.lines.first, let last = place.lines.last {
                let card = place.card
                let width = card.map { max(Self.narrowest, $0.frame.width) } ?? min(Self.width, pane.size.width - 2 * Self.gap)
                let left = card.map { $0.side == .right ? $0.frame.maxX - width : $0.frame.minX } ?? last.maxX - width / 2
                let x = max(Self.gap, min(left, pane.size.width - width - Self.gap)).rounded()
                let wanted = card.map { $0.frame.minY - top }
                    ?? (isBelow ? last.maxY - top + Self.gap : first.minY - top - Self.gap - height)
                let y = isTyping ? min(wanted, pane.size.height - Self.gap - height) : wanted
                NoteEditor(reader: reader, id: id, width: width, floating: true) {}
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { (height, place.height) = ($0, $0) }
                    .modifier(Arriving(from: card.map { UnitPoint(x: $0.side == .right ? 0 : 1, y: 0) }
                        ?? UnitPoint(x: min(max((last.maxX - x) / width, 0), 1), y: isBelow ? 0 : 1)))
                    .id(id)
                    .offset(x: x, y: y)
                    .onChange(of: Occasion(id: id, room: pane.size.height, isMeasured: height > 0), initial: true) {
                        guard $1.isMeasured else { return }
                        // A new note has the keyboard on its way, and would only have to move again for it.
                        let coming = reader.draft.isEmpty && !isTyping ? keyboard : 0
                        settle(first: first.minY - top, last: last.maxY - top, room: pane.size.height - coming)
                    }
                    .onChange(of: last.maxY) {
                        guard isTyping, isBelow, card == nil else { return }
                        let needed = height + 2 * Self.gap
                        let fits = last.maxY - top + needed <= pane.size.height + 1
                        if isMakingRoom {
                            if fits { isMakingRoom = false }
                        } else if !fits, first.minY - top >= needed {
                            withAnimation(.snappy(duration: 0.2)) { isBelow = false }
                        }
                    }
            }
        }
        .onGeometryChange(for: CGSize.self) {
            let insets = $0.safeAreaInsets
            return CGSize(width: $0.frame(in: .global).maxX, height: $0.size.height + insets.top + insets.bottom)
        } action: { window = $0 }
        .background { OutsideTouches { reader.closeNote(save: true) }.allowsHitTesting(false) }
        .onChange(of: reader.openID) { if $1 == nil { (height, isMakingRoom, place.height) = (0, false, 0) } }
    }

    /// Under the last line or over the first, so the words stay in sight. Where neither has room, the page is scrolled to make it,
    /// as little as will do: over the words only they have to come clear of the keyboard, under them the note does too.
    private func settle(first: CGFloat, last: CGFloat, room: CGFloat) {
        // An editor grows as it is typed in.
        let needed = height + 2 * Self.gap
        isMakingRoom = false
        if place.card != nil {
            // Beside the page it covers no words. They only have to come clear of the keyboard.
            if last + Self.gap > room { place.scroll(last + Self.gap - room) }
            return
        }
        if room - last >= needed { isBelow = true; return }
        let hidden = max(0, last + Self.gap - room)
        if first - hidden >= needed {
            isBelow = false
            if hidden > 0 { place.scroll(hidden) }
        } else {
            isBelow = true
            isMakingRoom = true
            place.scroll(last + needed - room)
        }
    }
}

/// While it is on screen, tells of each touch in the window outside its own frame, which goes on to what it was meant for.
private struct OutsideTouches: UIViewRepresentable {
    let touched: () -> Void

    func makeUIView(context: Context) -> Watcher { Watcher() }
    func updateUIView(_ view: Watcher, context: Context) { view.touched = touched }

    final class Watcher: UIView, UIGestureRecognizerDelegate {
        var touched: () -> Void = {}
        private lazy var recognizer = {
            let recognizer = UITapGestureRecognizer()
            recognizer.delegate = self
            recognizer.cancelsTouchesInView = false
            return recognizer
        }()

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            recognizer.view?.removeGestureRecognizer(recognizer)
            newWindow?.addGestureRecognizer(recognizer)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // Menus lie over the app's own views, and may belong to the note.
            if let app = window?.rootViewController?.view, touch.view?.isDescendant(of: app) == true,
               !bounds.contains(touch.location(in: self)) { touched() }
            return false
        }
    }
}

/// The four colours and Note, and in a PDF Explain, at the front of the menu the system shows over selected text.
@MainActor
enum HighlightEditMenu {
    static func insert(into builder: any UIMenuBuilder, highlight: @escaping (HighlightColor, _ note: Bool) -> Void,
                       explain: (() -> Void)? = nil) {
        let colors = HighlightColor.allCases.map { color in
            // With a title the menu shows only that, and four of them fill it.
            let image = dot(color)
            image.accessibilityLabel = "Highlight in \(color.rawValue)"
            return UIAction(title: "", image: image) { _ in highlight(color, false) }
        }
        let note = UIAction(title: "Note") { _ in highlight(.yellow, true) }
        let explained = explain.map { explain in [UIAction(title: "Explain") { _ in explain() }] } ?? []
        builder.insertSibling(UIMenu(options: .displayInline, children: colors + [note] + explained), beforeMenu: .standardEdit)
    }

    /// As the swatches in a note are.
    private static func dot(_ color: HighlightColor) -> UIImage {
        let size = CGSize(width: 22, height: 22)
        return UIGraphicsImageRenderer(size: size).image { context in
            let circle = CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)
            UIColor(Swatch.shade(color)).setFill()
            context.cgContext.fillEllipse(in: circle)
            UIColor(Color.kk.hairline).setStroke()
            context.cgContext.strokeEllipse(in: circle)
        }.withRenderingMode(.alwaysOriginal)
    }
}
#endif
