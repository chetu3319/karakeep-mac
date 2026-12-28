import Foundation

public struct BookmarkList: Sendable, Equatable, Decodable, Identifiable {
    public let id: String
    public let name: String
    public let description: String?
    public let icon: String?
    public let parentId: String?
    public let type: String
    public let query: String?
    /// "viewer" for a list someone else shares to be read only. Older servers don't say.
    public let userRole: String?

    public init(id: String, name: String, description: String? = nil, icon: String? = nil,
                parentId: String? = nil, type: String = "manual", query: String? = nil,
                userRole: String? = nil) {
        self.id = id
        self.name = name
        self.description = description
        self.icon = icon
        self.parentId = parentId
        self.type = type
        self.query = query
        self.userRole = userRole
    }
}

extension BookmarkList {
    /// Whether bookmarks can be put in it and taken out. Karakeep fills the smart ones itself.
    public var takesBookmarks: Bool { type == "manual" && userRole != "viewer" }

    /// The list's icon when it is a single emoji, which is what Karakeep's picker stores; else nil.
    public var emoji: String? {
        guard let icon = icon?.trimmingCharacters(in: .whitespacesAndNewlines), icon.count == 1,
              let scalars = icon.first?.unicodeScalars, let first = scalars.first?.properties else { return nil }
        // Digits, "#" and "©" count as emoji to Unicode but are drawn as text unless U+FE0F follows.
        let drawnAsEmoji = first.isEmojiPresentation || scalars.contains("\u{FE0F}")
            || (first.isEmoji && scalars.first!.value >= 0x2000)
        return drawnAsEmoji ? icon : nil
    }
}
