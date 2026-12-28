import KarakeepKit
import SwiftUI

/// TextEditor scrolls inside its native view. Its paper needs to move with that text,
/// including when the caret scrolls into view by only part of a line.
struct EditorRules: View {
    let pitch: CGFloat
    @State private var offset: CGFloat = 0

    var body: some View {
        RuledText.Rules(pitch: pitch, offset: offset)
            .fill(Color.kk.cardRule)
            .background(ScrollReader(offset: $offset))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

#if os(macOS)
import AppKit
private typealias PlatformView = NSView
private typealias Editor = NSTextView
#else
import UIKit
private typealias PlatformView = UIView
private typealias Editor = UITextView
#endif

private struct ScrollReader {
    @Binding var offset: CGFloat

    final class Probe: PlatformView {
        var changed: (CGFloat) -> Void = { _ in }
        private weak var editor: Editor?

        // Find the text view covering this background, even when the sheet is over another editor.
        private func find(in view: PlatformView) -> Editor? {
            guard view.convert(view.bounds, to: self).intersects(bounds) else { return nil }
            if let editor = view as? Editor { return editor }
            return view.subviews.lazy.compactMap { self.find(in: $0) }.first
        }

        func attach() {
            guard editor == nil, window != nil, !bounds.isEmpty else { return }
            var parent = superview
            while let view = parent {
                if let found = find(in: view) {
                    editor = found
                    observe(found)
                    return
                }
                parent = view.superview
            }
        }

        #if os(macOS)
        override func layout() {
            super.layout()
            attach()
        }

        private func observe(_ editor: Editor) {
            guard let clip = editor.enclosingScrollView?.contentView else { return }
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
                                                   name: NSView.boundsDidChangeNotification, object: clip)
            scrolled()
        }

        @objc private func scrolled() {
            guard let editor else { return }
            changed(editor.visibleRect.minY - editor.textContainerOrigin.y)
        }
        #else
        private var observation: NSKeyValueObservation?

        override func layoutSubviews() {
            super.layoutSubviews()
            attach()
        }

        private func observe(_ editor: Editor) {
            observation = editor.observe(\.contentOffset, options: [.initial, .new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.changed(view.contentOffset.y - view.textContainerInset.top) }
            }
        }
        #endif
    }
}

#if os(macOS)
extension ScrollReader: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.changed = { offset = $0 } }
}
#else
extension ScrollReader: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) { view.changed = { offset = $0 } }
}
#endif
