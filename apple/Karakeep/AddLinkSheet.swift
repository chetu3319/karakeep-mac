import KarakeepKit
import SwiftUI

/// Adds a link to the library, in the list being looked at unless another is chosen.
struct AddLinkSheet: View {
    let library: Library
    var text = ""
    var failure: AddFailure?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        LinkForm(lists: library.manualLists, list: listLookedAt, text: text, failure: failure,
                 paperTitle: { await library.papers.title(of: $0) },
                 add: { url, list throws(AddFailure) in try await library.add(url, to: list) },
                 close: { dismiss() })
    }

    /// Only if a link can be put in it.
    private var listLookedAt: BookmarkList.ID? {
        guard case .list(let id) = library.selection, library.manualLists.contains(where: { $0.list.id == id }) else { return nil }
        return id
    }
}

// MARK: Menu command

extension FocusedValues {
    /// Whether the sheet is open, in a signed-in window.
    @Entry var isAddingLink: Binding<Bool>?
}

/// File ▸ Add Link…, where New would be.
struct AddLinkCommands: Commands {
    @FocusedValue(\.isAddingLink) private var isAddingLink

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Link…") { isAddingLink?.wrappedValue = true }
                .keyboardShortcut("n")
                .disabled(isAddingLink == nil)
        }
    }
}

#Preview("Add link, light") {
    Loaded { AddLinkSheet(library: $0) }
}
#Preview("Add link, dark") {
    Loaded { AddLinkSheet(library: $0, text: "example.com/page") }.environment(\.linkDetails, PreviewDetails(title: "Notes on a quieter interface")).preferredColorScheme(.dark)
}
#Preview("Add link, error") {
    Loaded { AddLinkSheet(library: $0, text: "example.com/page", failure: .link(.unreachable)) }
}
