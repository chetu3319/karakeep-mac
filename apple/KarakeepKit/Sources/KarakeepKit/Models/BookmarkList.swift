import Foundation

public struct BookmarkList: Sendable, Equatable, Decodable, Identifiable {
    public let id: String
    public let name: String
    public let description: String?
    public let icon: String?
    public let parentId: String?
    public let type: String
    public let query: String?

    public init(id: String, name: String, description: String? = nil, icon: String? = nil,
                parentId: String? = nil, type: String = "manual", query: String? = nil) {
        self.id = id
        self.name = name
        self.description = description
        self.icon = icon
        self.parentId = parentId
        self.type = type
        self.query = query
    }
}
