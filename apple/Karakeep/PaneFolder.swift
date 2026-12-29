#if os(macOS)
import AppKit
import SwiftUI

/// Closes the sidebar and the list for an expanded page, and opens them again. Nothing else closes them. A `NavigationSplitView` of
/// three columns takes no notice of `detailOnly` on the Mac, so this asks the split view under it.
struct PaneFolder: NSViewRepresentable {
    let isExpanded: Bool

    func makeNSView(context: Context) -> FolderView { FolderView() }

    func updateNSView(_ view: FolderView, context: Context) {
        view.isExpanded = isExpanded
    }

    final class FolderView: NSView {
        var isExpanded = false {
            didSet { if isExpanded != oldValue { fold(animated: true) } }
        }
        /// Where the sidebar and the list ended when the page was expanded.
        private var dividers: [CGFloat] = []
        private var isOpening = false
        private var sidebarLater: Task<Void, Never>?
        private weak var narrowed: NSSearchField?
        private var toolbarWatch: NSKeyValueObservation?
        private var sidebarWatch: [NSKeyValueObservation] = []
        private weak var panes: NSSplitViewController?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            toolbarWatch = nil
            sidebarWatch = []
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
            // No drag on its edge closes the sidebar, as none closes the list: the toolbar's buttons wouldn't fit over the list alone.
            // SwiftUI allows it again with every update.
            guard let sidebar = panes?.splitViewItems[0] else { return }
            sidebarWatch.append(sidebar.observe(\.canCollapse, options: .initial) { [weak self] _, _ in
                MainActor.assumeIsolated {
                    if let sidebar = self?.panes?.splitViewItems[0], sidebar.canCollapse { sidebar.canCollapse = false }
                }
            })
            // Left closed in an earlier version, or by a small window.
            sidebarWatch.append(sidebar.observe(\.isCollapsed) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, !self.isExpanded, !self.isOpening, let sidebar = self.panes?.splitViewItems[0] else { return }
                    if sidebar.isCollapsed { sidebar.isCollapsed = false }
                }
            })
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
                    dividers = panes?.splitView.arrangedSubviews.prefix(2).map(\.frame.maxX) ?? []
                }
                isOpening = false
                set(list, collapsed: true)
                set(sidebar, collapsed: true)
            } else {
                set(list, collapsed: false)
                guard animated else {
                    set(sidebar, collapsed: false)
                    return
                }
                isOpening = true
                // The list reaches under the sidebar. Opened together, it slides out short by the sidebar's width, then jumps.
                sidebarLater = Task { [weak self] in
                    await self?.settled(list)
                    guard let self, !Task.isCancelled else { return }
                    set(sidebar, collapsed: false)
                    await settled(list)
                    if !Task.isCancelled { await glide() }
                    if !Task.isCancelled { isOpening = false }
                }
            }
        }

        /// Back to the widths they had, which they have already unless something stopped them halfway.
        private func glide() async {
            guard let split = panes?.splitView, dividers.count == 2 else { return }
            let from = split.arrangedSubviews.prefix(2).map(\.frame.maxX)
            guard zip(from, dividers).contains(where: { abs($0 - $1) > 1 }) else { return }
            for step in 1...12 where !Task.isCancelled {
                let done = CGFloat(step) / 12, eased = done * done * (3 - 2 * done)
                // The list's end is set each time too, as the sidebar's pushes it along.
                for index in 0...1 {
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
