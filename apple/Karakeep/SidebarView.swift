import KarakeepKit
import SwiftUI

/// All bookmarks, then the lists as a tree, then the tags. Selection, disclosure and material are the
/// system's; only what is inside each row is ours.
struct SidebarView: View {
    @Bindable var library: Library
    @AppStorage("sidebar.listsOpen") private var listsOpen = true
    @AppStorage("sidebar.tagsOpen") private var tagsOpen = true
    /// Ids of the folded lists, one per line.
    @AppStorage("sidebar.foldedLists") private var foldedLists = ""

    private var folded: Binding<Set<String>> {
        Binding(
            get: { Set(foldedLists.split(separator: "\n").map(String.init)) },
            set: { foldedLists = $0.sorted().joined(separator: "\n") })
    }

    var body: some View {
        List(selection: $library.selection) {
            SidebarRow(name: "All bookmarks", count: library.total) {
                Image(systemName: "tray.full")
                    .font(.kk.caption)
                    .foregroundStyle(Color.kk.onSignal)
                    .frame(width: 20, height: 20)
                    .background(Color.kk.signal, in: RoundedRectangle(cornerRadius: Metrics.radiusSm))
            }
            .tag(SidebarItem.all)

            DottedRule(.sub)
                .selectionDisabled()
                .listRowSeparator(.hidden)

            if !library.lists.isEmpty {
                Section(isExpanded: $listsOpen) {
                    ForEach(library.lists) { ListTreeRow(node: $0, folded: folded) }
                } header: {
                    kicker("01 · Lists", color: .kk.greenInk)
                }
            }

            if !library.tags.isEmpty {
                Section(isExpanded: $tagsOpen) {
                    ForEach(library.tags) { tag in
                        SidebarRow(name: tag.name, count: tag.numBookmarks) {
                            Circle()
                                .fill(TagColor.forTag(id: tag.id).color)
                                .frame(width: 6, height: 6)
                        }
                        .tag(SidebarItem.tag(tag.id))
                    }
                } header: {
                    kicker("02 · Tags", color: .kk.pinkInk)
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func kicker(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.kk.kicker)
            .textCase(.uppercase)
            .tracking(0.88)
            .foregroundStyle(color)
    }
}

/// A 20 pt mark, a name and, where known, a count.
private struct SidebarRow<Mark: View>: View {
    let name: String
    var count: Int?
    @ViewBuilder let mark: Mark

    var body: some View {
        HStack(spacing: Metrics.space2) {
            mark
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            Text(name)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(name)
            Spacer(minLength: 0)
            if let count {
                Text(count.formatted())
                    .font(.kk.numeral)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One list and, under a disclosure triangle, the lists inside it.
private struct ListTreeRow: View {
    let node: ListNode
    @Binding var folded: Set<String>

    var body: some View {
        if node.children.isEmpty {
            row
        } else {
            DisclosureGroup(isExpanded: isExpanded) {
                ForEach(node.children) { ListTreeRow(node: $0, folded: $folded) }
            } label: {
                row
            }
        }
    }

    private var isExpanded: Binding<Bool> {
        Binding(
            get: { !folded.contains(node.id) },
            set: { open in
                if open { folded.remove(node.id) } else { folded.insert(node.id) }
            })
    }

    private var row: some View {
        SidebarRow(name: node.list.name) {
            if let emoji = node.list.emoji {
                Text(emoji)
            } else {
                Image(systemName: "list.bullet")
            }
        }
        .tag(SidebarItem.list(node.id))
    }
}

#Preview("Sidebar, light") {
    Loaded { SidebarView(library: $0) }.frame(width: 220, height: 480)
}
#Preview("Sidebar, dark") {
    Loaded { SidebarView(library: $0) }.frame(width: 220, height: 480)
        .preferredColorScheme(.dark)
}
