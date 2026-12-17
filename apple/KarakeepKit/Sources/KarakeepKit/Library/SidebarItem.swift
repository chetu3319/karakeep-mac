import Foundation

public enum SidebarItem: Hashable, Sendable {
    case all

    public var title: String {
        switch self {
        case .all: "All bookmarks"
        }
    }

    public var systemImage: String {
        switch self {
        case .all: "tray.full"
        }
    }
}
