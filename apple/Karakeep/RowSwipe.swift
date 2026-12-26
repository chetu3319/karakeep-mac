#if os(macOS)
import AppKit
#endif
import KarakeepKit
import SwiftUI

/// Which bookmark's row is slid aside, and how far. Apple's swipe action is always a pill and carries the whole row, dotted
/// line and all, so the list has its own.
@Observable @MainActor
final class RowSwipe {
    /// A key's side, with the space before it and the row's edge after it.
    #if os(macOS)
    static let keySide: CGFloat = 40
    #else
    static let keySide: CGFloat = 44
    #endif
    static let reveal = keySide + 2 * Metrics.space2

    private(set) var id: Bookmark.ID?
    /// Never above zero: the row only goes to the left.
    private(set) var offset: CGFloat = 0
    @ObservationIgnored private var start: CGFloat = 0
    @ObservationIgnored private var travel: CGFloat = 0
    @ObservationIgnored private var lastStep: CGFloat = 0

    /// Reads the distance only for the row it is about, so that the others aren't drawn again.
    func offset(of row: Bookmark.ID) -> CGFloat { id == row ? offset : 0 }

    func begin(_ row: Bookmark.ID) {
        if id != row { offset = 0 }
        id = row
        start = offset
        travel = 0
        lastStep = 0
    }

    func move(by step: CGFloat) {
        travel += step
        lastStep = step
        let wanted = min(0, start + travel)
        let past = -wanted - Self.reveal
        // It gives a little past the key, and no more.
        offset = past > 0 ? -Self.reveal - 16 * past / (past + 48) : wanted
    }

    /// Stays open if it was more than half way, or was still going that way with some speed. `speed` is how far it goes in a
    /// sixtieth of a second, for a finger, whose last step before lifting is often nothing.
    func end(speed: CGFloat? = nil) {
        let speed = speed ?? lastStep
        let opens = abs(speed) > 4 ? speed < 0 : offset < -Self.reveal / 2
        if opens { offset = -Self.reveal } else { close() }
    }

    func close() {
        guard id != nil else { return }
        offset = 0
        id = nil
    }
}

/// A row's content over its Delete key. The key follows the content in from the edge; what is outside this stays still.
struct SwipedRow<Content: View>: View {
    let id: Bookmark.ID
    let swipe: RowSwipe
    let delete: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        let offset = swipe.offset(of: id)
        content
            .offset(x: offset)
            #if os(iOS)
            // The sidebar floats over the list here, and the row would show through it. Open below for the lifted box's lip.
            .mask { Rectangle().padding(.vertical, -Metrics.space1) }
            #endif
            .overlay(alignment: .trailing) {
                Button(action: delete) {
                    // The key adds its own padding on each side.
                    let padding = KeyButtonStyle.padding(small: false)
                    Label("Delete", systemImage: "trash")
                        .labelStyle(.iconOnly)
                        .frame(width: RowSwipe.keySide - 2 * padding.across, height: RowSwipe.keySide - 2 * padding.down)
                }
                .buttonStyle(KeyButtonStyle.red)
                .help("Delete")
                .padding(.trailing, Metrics.space2)
                .offset(x: RowSwipe.reveal + offset)
                .opacity(offset < 0 ? 1 : 0)
                .allowsHitTesting(offset < 0)
                .accessibilityHidden(true)
            }
            .accessibilityAction(named: "Delete", delete)
    }
}

#if os(macOS)
/// Put behind the list: hears two-finger scrolling over it, keeps what goes sideways and leaves the rest to the list.
struct RowSwipeReader: NSViewRepresentable {
    let swipe: RowSwipe
    let ids: [Bookmark.ID]
    let animation: Animation?

    func makeNSView(context: Context) -> Reader { Reader() }

    func updateNSView(_ view: Reader, context: Context) {
        view.swipe = swipe
        view.ids = ids
        view.animation = animation
    }

    static func dismantleNSView(_ view: Reader, coordinator: ()) { view.stop() }

    @MainActor final class Reader: NSView {
        private enum Gesture {
            /// Too little movement yet to tell; the events wait here.
            case undecided([NSEvent])
            case sideways
            case others
        }

        var swipe: RowSwipe?
        var ids: [Bookmark.ID] = []
        var animation: Animation?
        private var gesture = Gesture.others
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown]) { [weak self] event in
                guard let self, event.window === self.window else { return event }
                return event.type == .scrollWheel ? self.scrolled(event) : self.clicked(event)
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// A click anywhere but on the key puts the row back.
        private func clicked(_ event: NSEvent) -> NSEvent? {
            guard let swipe, let open = swipe.id else { return event }
            let isOnKey = row(at: event).map { $0.id == open && $0.fromTrailing <= RowSwipe.reveal } ?? false
            if !isOnKey { withAnimation(animation) { swipe.close() } }
            return event
        }

        private func scrolled(_ event: NSEvent) -> NSEvent? {
            guard let swipe else { return event }
            if event.phase == .began {
                gesture = .undecided([])
            } else if event.phase == .mayBegin || (event.phase.isEmpty && event.momentumPhase.isEmpty) {
                // Fingers only resting, or a mouse's wheel: no part of an earlier swipe.
                gesture = .others
                if event.scrollingDeltaY != 0, row(at: event) != nil { withAnimation(animation) { swipe.close() } }
            }
            switch gesture {
            case .others:
                return event
            case .sideways:
                // What the fingers left over is not for the list either.
                if event.phase == .changed { swipe.move(by: sideways(event)) }
                if event.phase == .ended || event.phase == .cancelled { withAnimation(animation) { swipe.end() } }
                return nil
            case .undecided(let waiting):
                let (across, along) = (abs(event.scrollingDeltaX), abs(event.scrollingDeltaY))
                if across > along, let row = row(at: event), swipe.id == row.id || sideways(event) < 0 {
                    gesture = .sideways
                    swipe.begin(row.id)
                    swipe.move(by: sideways(event))
                    return nil
                }
                if across == 0, along == 0, event.phase == .began || event.phase == .changed || event.phase == .stationary {
                    gesture = .undecided(waiting + [event])
                    return nil
                }
                gesture = .others
                if along > 0, row(at: event) != nil { withAnimation(animation) { swipe.close() } }
                waiting.forEach { window?.sendEvent($0) }
                return event
            }
        }

        /// To the left is below zero, however the Mac's scrolling direction is set.
        private func sideways(_ event: NSEvent) -> CGFloat {
            event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        }

        /// The bookmark under the pointer, and how far the pointer is from its trailing edge.
        private func row(at event: NSEvent) -> (id: Bookmark.ID, fromTrailing: CGFloat)? {
            guard bounds.contains(convert(event.locationInWindow, from: nil)), let content = window?.contentView else { return nil }
            var view = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)
            while let current = view, !(current is NSTableView) { view = current.superview }
            guard let table = view as? NSTableView else { return nil }
            let point = table.convert(event.locationInWindow, from: nil)
            let index = table.row(at: point)
            guard ids.indices.contains(index) else { return nil }
            return (ids[index], table.bounds.maxX - point.x)
        }
    }
}
#else
/// A row's sideways pan, by a finger or two on a trackpad. Anything more up and down than across is left to the list, and
/// so is a pull to the right on a row that isn't open, for the sidebar.
struct RowPan: UIGestureRecognizerRepresentable {
    let id: Bookmark.ID
    let swipe: RowSwipe
    let animation: Animation?

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.allowedScrollTypesMask = .continuous
        pan.delegate = context.coordinator
        context.coordinator.begins = { [id, swipe] in $0.x < 0 || swipe.id == id }
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.begins = { [id, swipe] in $0.x < 0 || swipe.id == id }
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed:
            if pan.state == .began { swipe.begin(id) }
            swipe.move(by: pan.translation(in: nil).x)
            pan.setTranslation(.zero, in: nil)
        case .ended, .cancelled:
            withAnimation(animation) { swipe.end(speed: pan.velocity(in: nil).x / 60) }
        default:
            break
        }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Given which way it is going.
        var begins: (CGPoint) -> Bool = { _ in false }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: nil)
            return abs(velocity.x) > abs(velocity.y) && begins(velocity)
        }

        /// The list waits to hear that this isn't a swipe, so the two never move at once.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
#endif
