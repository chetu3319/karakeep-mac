#if os(macOS)
import AppKit
import SwiftUI

/// Put behind a row of a `List`: turns off the table's own square selection fill so the row can draw
/// its own. Selection itself, arrow keys and VoiceOver stay the system's.
struct SystemSelectionHidden: NSViewRepresentable {
    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) { view.apply() }

    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let table = enclosingScrollView?.documentView as? NSTableView,
                  table.selectionHighlightStyle != .none else { return }
            table.selectionHighlightStyle = .none
        }
    }
}
#endif
