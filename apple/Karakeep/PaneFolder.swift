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
        /// Where the sidebar and the list ended when the page was expanded.
        private var dividers: [CGFloat] = []
        private var isOpening = false
        private var sidebarLater: Task<Void, Never>?
        private weak var narrowed: NSSearchField?
        private var toolbarWatch: NSKeyValueObservation?
        private var sidebarWatch: NSKeyValueObservation?
        private weak var panes: NSSplitViewController?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            sidebarWatch = nil
            toolbarWatch = nil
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
            // The toolbar comes after the view, and is changed with every bookmark and tab.
            toolbarWatch = window?.observe(\.toolbar?.items, options: .initial) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.closeUpToSearch() }
            }
            // The system's own sidebar button, or a drag from the edge, brings the list back as well.
            sidebarWatch = panes?.splitViewItems[0].observe(\.isCollapsed, options: .new) { [weak self] _, change in
                let isOpen = change.newValue == false
                MainActor.assumeIsolated {
                    guard let self, self.isExpanded, isOpen else { return }
                    self.hadSidebar = true
                    // Closed again before it has moved, as the list has to come first. Not from in here, where it is still opening.
                    Task {
                        // By the animator, which also stops the slide that has begun.
                        NSAnimationContext.runAnimationGroup {
                            $0.duration = 0
                            self.panes?.splitViewItems[0].animator().isCollapsed = true
                        }
                        self.ended()
                    }
                }
            }
        }

        /// The system stretches the space before its search field. Between that and the one before Details/Web, the buttons would
        /// float in the middle, and drift as the pane widens.
        private func closeUpToSearch() {
            guard let items = window?.toolbar?.items, let search = items.firstIndex(where: { $0 is NSSearchToolbarItem }) else { return }
            // As wide as a small window has room for with the panes open. A wider one would grow as they close, and move the buttons.
            if let field = (items[search] as? NSSearchToolbarItem)?.searchField, field !== narrowed {
                field.widthAnchor.constraint(lessThanOrEqualToConstant: 200).isActive = true
                narrowed = field
            }
            guard search > 0, items[search - 1].itemIdentifier == .flexibleSpace else { return }
            // Only when there is another to push everything to the end. With nothing to read, this one does.
            let hides = items[..<(search - 1)].lastIndex { $0.itemIdentifier == .flexibleSpace }.map { $0 > 0 } ?? false
            if items[search - 1].isHidden != hides { items[search - 1].isHidden = hides }
        }

        private func fold(animated: Bool) {
            sidebarLater?.cancel()
            guard let items = panes?.splitViewItems else { return }
            let sidebar = items[0], list = items[1]
            func set(_ item: NSSplitViewItem, collapsed: Bool) {
                guard item.isCollapsed != collapsed else { return }
                if animated { item.animator().isCollapsed = collapsed } else { item.isCollapsed = collapsed }
            }
            if isExpanded {
                // Pressed again while they were still opening, it goes back to what they were opening to.
                if !isOpening {
                    hadSidebar = !sidebar.isCollapsed
                    dividers = panes?.splitView.arrangedSubviews.prefix(2).map(\.frame.maxX) ?? []
                }
                isOpening = false
                set(list, collapsed: true)
                set(sidebar, collapsed: true)
            } else {
                set(list, collapsed: false)
                guard animated else { return }
                isOpening = true
                // The list reaches under the sidebar. Opened together, it slides out short by the sidebar's width, then jumps.
                sidebarLater = Task { [weak self] in
                    await self?.settled(list)
                    guard let self, !Task.isCancelled else { return }
                    if hadSidebar {
                        set(sidebar, collapsed: false)
                        await settled(list)
                    }
                    if !Task.isCancelled { await glide() }
                    if !Task.isCancelled { isOpening = false }
                }
            }
        }

        /// Back to the widths they had, which they have already unless something stopped them halfway.
        private func glide() async {
            guard let split = panes?.splitView, dividers.count == 2 else { return }
            let from = split.arrangedSubviews.prefix(2).map(\.frame.maxX)
            // The list's end is set each time too, as the sidebar's pushes it along.
            let edges = hadSidebar ? [0, 1] : [1]
            guard edges.contains(where: { abs(from[$0] - dividers[$0]) > 1 }) else { return }
            for step in 1...12 where !Task.isCancelled {
                let done = CGFloat(step) / 12, eased = done * done * (3 - 2 * done)
                for index in edges {
                    split.setPosition((from[index] + (dividers[index] - from[index]) * eased).rounded(), ofDividerAt: index)
                }
                try? await Task.sleep(for: .milliseconds(12))
            }
        }

        /// Until the panes have stopped moving, with the list open.
        private func settled(_ list: NSSplitViewItem) async {
            var last: [CGFloat] = [], still = 0
            for _ in 0..<60 where !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(20))
                guard let views = panes?.splitView.arrangedSubviews, views.count == 3 else { return }
                // The list's own view keeps its width while it slides, so its end is where the page starts.
                let now = [views[0].frame.maxX, views[2].frame.minX]
                still = now == last && now[1] >= list.minimumThickness ? still + 1 : 0
                if still == 2 { return }
                last = now
            }
        }
    }
}
#endif
