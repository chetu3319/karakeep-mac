import Foundation

/// A list with the lists nested inside it.
public struct ListNode: Identifiable, Equatable, Sendable {
    public let list: BookmarkList
    public let children: [ListNode]

    public var id: BookmarkList.ID { list.id }

    /// Every list in order, and how deep it is nested.
    public static func flat(_ nodes: [ListNode], depth: Int = 0) -> [(list: BookmarkList, depth: Int)] {
        nodes.flatMap { [($0.list, depth)] + flat($0.children, depth: depth + 1) }
    }

    /// Nests lists under their parents, sorted by name at every level. A list whose parent is missing
    /// is top level; a loop of parents is cut at one of its members, so every list appears once.
    public static func tree(_ lists: [BookmarkList]) -> [ListNode] {
        let sorted = lists.sorted(by: precedes)
        let byID = Dictionary(sorted.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var childrenOf: [BookmarkList.ID: [BookmarkList]] = [:]
        var roots: [BookmarkList] = []
        for list in sorted {
            if let parent = list.parentId, byID[parent] != nil {
                childrenOf[parent, default: []].append(list)
            } else {
                roots.append(list)
            }
        }

        var placed: Set<BookmarkList.ID> = []
        func node(_ list: BookmarkList) -> ListNode {
            placed.insert(list.id)
            var children: [ListNode] = []
            for child in childrenOf[list.id] ?? [] where !placed.contains(child.id) {
                children.append(node(child))
            }
            return ListNode(list: list, children: children)
        }

        var tree = roots.map(node)
        // What is left is in a parent loop or hangs below one.
        for list in sorted where !placed.contains(list.id) {
            var top = list
            var seen: Set<BookmarkList.ID> = []
            while seen.insert(top.id).inserted, let parent = top.parentId.flatMap({ byID[$0] }) {
                top = parent
            }
            tree.append(node(top))
        }
        return tree.sorted { precedes($0.list, $1.list) }
    }

    private static func precedes(_ a: BookmarkList, _ b: BookmarkList) -> Bool {
        switch a.name.localizedStandardCompare(b.name) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: a.id < b.id
        }
    }
}
