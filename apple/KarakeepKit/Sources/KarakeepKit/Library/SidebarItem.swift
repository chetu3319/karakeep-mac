import Foundation

public enum SidebarItem: Hashable, Sendable {
    case all
    case favourites
    case archive
    case list(BookmarkList.ID)
    case tag(Tag.ID)
}
