#if os(macOS)
import AppKit
import SwiftUI

/// Closes the sidebar and the list for an expanded page, and opens them again. A `NavigationSplitView` of three columns takes no
/// notice of `detailOnly` on the Mac, so this asks the split view under it.
struct PaneFolder: NSViewRepresentable {
    @Binding var isExpanded: Bool

    func makeNSView(context: Context) -> FolderView { FolderView() }

    func updateNSView(_ view: FolderView, context: Context) {
        view.ended = { isExpanded = false }
        view.isExpanded = isExpanded
    }

    final class FolderView: NSView {
        var ended: () -> Void = {}
        var isExpanded = false {
            didSet { if isExpanded != oldValue { fold(animated: true) } }
        }
        /// Whether the sidebar was open when the page was expanded, to go back to.
        private var hadSidebar = true
        private var sidebarWatch: NSKeyValueObservation?
        private weak var panes: NSSplitViewController?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            sidebarWatch = nil
            panes = nil
            guard window != nil else { return }
            var view = superview
            while let at = view {
                if let found = (at as? NSSplitView)?.delegate as? NSSplitViewController, found.splitViewItems.count == 3 {
                    panes = found
                    break
                }
                view = at.superview
            }
            // The system reopens the window with the panes as they were left, and the page isn't expanded any more.
            fold(animated: false)
            // The system's own sidebar button, or a drag from the edge, brings the list back as well.
            sidebarWatch = panes?.splitViewItems[0].observe(\.isCollapsed, options: .new) { [weak self] _, change in
                let isOpen = change.newValue == false
                MainActor.assumeIsolated {
                    guard let self, self.isExpanded, isOpen else { return }
                    self.hadSidebar = true
                    self.ended()
                }
            }
        }

        private func fold(animated: Bool) {
            guard let items = panes?.splitViewItems else { return }
            let sidebar = items[0], list = items[1]
            if isExpanded { hadSidebar = !sidebar.isCollapsed }
            let showsSidebar = !isExpanded && hadSidebar
            func set(_ item: NSSplitViewItem, collapsed: Bool) {
                guard item.isCollapsed != collapsed else { return }
                if animated { item.animator().isCollapsed = collapsed } else { item.isCollapsed = collapsed }
            }
            set(list, collapsed: isExpanded)
            if isExpanded || (animated && showsSidebar) { set(sidebar, collapsed: isExpanded) }
        }
    }
}
#endif
