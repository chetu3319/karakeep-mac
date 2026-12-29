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
    #if os(iOS)
    @State private var showsAccount = false
    #endif

    private var folded: Binding<Set<String>> {
        Binding(
            get: { Set(foldedLists.split(separator: "\n").map(String.init)) },
            set: { foldedLists = $0.sorted().joined(separator: "\n") })
    }

    #if os(macOS)
    private var chosen: Binding<SidebarItem> { $library.selection }
    #else
    /// The list on iPad can hold no selection for a moment; the library always has one.
    private var chosen: Binding<SidebarItem?> {
        Binding(get: { library.selection }, set: { if let new = $0 { library.selection = new } })
    }
    #endif

    var body: some View {
        List(selection: chosen) {
            SidebarRow(name: "All bookmarks", count: library.total) {
                tile("tray.full", ink: .kk.onSignal, fill: .kk.signal)
            }
            .modifier(Choice(item: .all, chosen: library.selection))

            SidebarRow(name: "Favourites", count: library.favouriteCount) {
                tile(MarkSymbol.favourite(true), ink: .kk.onYellow, fill: .kk.yellow)
            }
            .modifier(Choice(item: .favourites, chosen: library.selection))

            SidebarRow(name: "Archive", count: library.archivedCount) {
                tile(MarkSymbol.archive(true), ink: .kk.paper, fill: .kk.inkMuted)
            }
            .modifier(Choice(item: .archive, chosen: library.selection))

            SidebarRow(name: "Highlights", count: library.highlightCount) {
                tile("highlighter", ink: .kk.onYellow, fill: .kk.yellow)
            }
            .modifier(Choice(item: .highlights, chosen: library.selection))

            // On iPad it would take a whole row, and the next kicker already says that something else begins.
            #if os(macOS)
            DottedRule(.sub)
                .selectionDisabled()
                .listRowSeparator(.hidden)
            #endif

            if !library.lists.isEmpty {
                Section(isExpanded: $listsOpen) {
                    ForEach(library.lists) { ListTreeRow(node: $0, chosen: library.selection, folded: folded) }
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
                        .modifier(Choice(item: .tag(tag.id), chosen: library.selection))
                    }
                } header: {
                    kicker("02 · Tags", color: .kk.pinkInk)
                }
            }
        }
        .listStyle(.sidebar)
        // iPad has no Settings window.
        #if os(iOS)
        .toolbar {
            ToolbarItem {
                Button("Account", systemImage: "person.crop.circle") { showsAccount = true }
            }
        }
        .sheet(isPresented: $showsAccount) { AccountSheet() }
        #endif
    }

    private func tile(_ symbol: String, ink: Color, fill: Color) -> some View { SidebarTile(symbol: symbol, ink: ink, fill: fill) }

    private func kicker(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.kk.kicker)
            .textCase(.uppercase)
            .tracking(0.88)
            .foregroundStyle(color)
    }
}

#if os(iOS)
/// What the Mac shows in Settings.
private struct AccountSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SettingsView { dismiss() }
            .frame(idealWidth: 584)
            .fixedSize(horizontal: false, vertical: true)
            .presentationSizing(.fitted)
            .presentationBackground(Color.kk.paper)
    }
}
#endif

/// The chosen row. The Mac's is the system's; on iPad it is the pane that the chosen bookmark is on, too.
private struct Choice: ViewModifier {
    let item: SidebarItem
    let chosen: SidebarItem

    func body(content: Content) -> some View {
        content
            .tag(item)
            #if os(iOS)
            .listRowBackground(item == chosen ? LiftedBox().padding(.bottom, 2) : nil)
            #endif
    }
}

private struct SidebarTile: View {
    let symbol: String
    let ink: Color
    let fill: Color
    @ScaledMetric(relativeTo: .body) private var side = 20

    var body: some View {
        Image(systemName: symbol)
            .font(.kk.caption)
            .foregroundStyle(ink)
            .frame(width: side, height: side)
            .background(fill, in: RoundedRectangle(cornerRadius: Metrics.radiusSm))
    }
}

/// A 20 pt mark, which grows with the text, a name and, where known, a count.
private struct SidebarRow<Mark: View>: View {
    let name: String
    var count: Int?
    @ViewBuilder let mark: Mark
    @ScaledMetric(relativeTo: .body) private var side = 20
    @Environment(\.dynamicTypeSize) private var textSize

    /// The count is at the row's end, or below the name when the text is very large.
    private var words: AnyLayout {
        textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: Metrics.space2))
    }

    var body: some View {
        HStack(spacing: Metrics.space2) {
            mark
                .frame(width: side, height: side)
                .accessibilityHidden(true)
            words {
                Text(name)
                    #if os(macOS)
                    .lineLimit(1)
                    #else
                    // There is no pointer to rest on it for the whole name.
                    .lineLimit(2)
                    .foregroundStyle(Color.kk.ink)
                    #endif
                    .truncationMode(.tail)
                    .help(name)
                if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let count {
                    Text(count.formatted())
                        .font(.kk.numeral)
                        #if os(macOS)
                        .foregroundStyle(.secondary)
                        #else
                        .foregroundStyle(Color.kk.inkMuted)
                        #endif
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One list and, under a disclosure triangle, the lists inside it.
private struct ListTreeRow: View {
    let node: ListNode
    let chosen: SidebarItem
    @Binding var folded: Set<String>

    var body: some View {
        if node.children.isEmpty {
            row
        } else {
            DisclosureGroup(isExpanded: isExpanded) {
                ForEach(node.children) { ListTreeRow(node: $0, chosen: chosen, folded: $folded) }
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
                // Wider than its place on iPad, which would cut its side off.
                Text(emoji).fixedSize()
            } else {
                Image(systemName: "list.bullet")
            }
        }
        .modifier(Choice(item: .list(node.id), chosen: chosen))
    }
}

#Preview("Sidebar, light") {
    Loaded { SidebarView(library: $0) }.frame(width: 220, height: 480)
}
#Preview("Sidebar, dark") {
    Loaded { SidebarView(library: $0) }.frame(width: 220, height: 480)
        .preferredColorScheme(.dark)
}
