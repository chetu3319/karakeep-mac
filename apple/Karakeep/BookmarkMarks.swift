import KarakeepKit
import SwiftUI

/// What marks a favourite and an archived bookmark, wherever they are shown.
enum MarkSymbol {
    static func favourite(_ on: Bool) -> String { on ? "star.fill" : "star" }
    static func archive(_ on: Bool) -> String { on ? "archivebox.fill" : "archivebox" }
}

/// Favourite and Archive, for a menu.
struct MarkButtons: View {
    let bookmark: Bookmark
    let library: Library
    var hasShortcuts = false

    var body: some View {
        Button(bookmark.favourited ? "Remove from Favourites" : "Add to Favourites",
               systemImage: bookmark.favourited ? "star.slash" : "star") {
            Task { await library.setFavourite(bookmark, !bookmark.favourited) }
        }
        .keyboardShortcut(hasShortcuts ? KeyboardShortcut("d") : nil)
        // Mail's shortcut for the same.
        Button(bookmark.archived ? "Unarchive" : "Archive", systemImage: bookmark.archived ? "tray.and.arrow.up" : "archivebox") {
            Task { await library.setArchived(bookmark, !bookmark.archived) }
        }
        .keyboardShortcut(hasShortcuts ? KeyboardShortcut("a", modifiers: [.control, .command]) : nil)
    }
}

/// The two as keys on the Details page. Each stays in its place, filled in while it is on.
struct MarkKeys: View {
    let bookmark: Bookmark
    let library: Library

    var body: some View {
        Button {
            Task { await library.setFavourite(bookmark, !bookmark.favourited) }
        } label: {
            // The guide's colour for favourites.
            Label("Favourite", systemImage: MarkSymbol.favourite(bookmark.favourited))
                .foregroundStyle(bookmark.favourited ? Color.kk.yellowInk : Color.kk.ink)
        }
        .help(bookmark.favourited ? "Remove from Favourites (⌘D)" : "Add to Favourites (⌘D)")
        .accessibilityAddTraits(bookmark.favourited ? .isSelected : [])
        .labelStyle(.iconOnly)
        .buttonStyle(KeyButtonStyle())
        Button("Archive", systemImage: MarkSymbol.archive(bookmark.archived)) {
            Task { await library.setArchived(bookmark, !bookmark.archived) }
        }
        .help(bookmark.archived ? "Unarchive (⌃⌘A)" : "Archive (⌃⌘A)")
        .accessibilityAddTraits(bookmark.archived ? .isSelected : [])
        .labelStyle(.iconOnly)
        .buttonStyle(KeyButtonStyle())
    }
}

/// The bookmark that is open, for the menu bar.
struct OpenBookmark {
    let bookmark: Bookmark
    let library: Library
}

extension FocusedValues {
    @Entry var openBookmark: OpenBookmark?
}

/// The Bookmark menu. Works while a page or PDF is being read too.
struct BookmarkCommands: Commands {
    @FocusedValue(\.openBookmark) private var open

    var body: some Commands {
        CommandMenu("Bookmark") {
            if let open {
                MarkButtons(bookmark: open.bookmark, library: open.library, hasShortcuts: true)
            } else {
                Button("Add to Favourites") {}.disabled(true)
                Button("Archive") {}.disabled(true)
            }
        }
    }
}
