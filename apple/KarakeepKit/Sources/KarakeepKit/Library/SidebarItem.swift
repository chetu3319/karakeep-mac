import Foundation

public enum SidebarItem: Hashable, Sendable {
    case all
    case list(BookmarkList.ID)
    case tag(Tag.ID)
}
