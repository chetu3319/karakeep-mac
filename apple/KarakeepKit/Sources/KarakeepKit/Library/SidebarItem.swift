import Foundation

public enum SidebarItem: Hashable, Sendable {
    case all
    case favourites
    case archive
    /// The highlights of all bookmarks, which `Library.allHighlights` has.
    case highlights
    case list(BookmarkList.ID)
    case tag(Tag.ID)
}
