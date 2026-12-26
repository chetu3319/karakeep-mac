import SwiftUI

extension FocusedValues {
    /// Whether the search field has the keyboard. Set while the library shows.
    @Entry var isSearching: Binding<Bool>?
}

/// Search Bookmarks in the Edit menu, with the shortcut Mail and Notes use. Command-F is left for finding in a page.
struct SearchCommands: Commands {
    @FocusedValue(\.isSearching) private var isSearching

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("Search Bookmarks") { isSearching?.wrappedValue = true }
                .keyboardShortcut("f", modifiers: [.option, .command])
                .disabled(isSearching == nil)
        }
    }
}
