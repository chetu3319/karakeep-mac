import Foundation

public struct TagRef: Sendable, Equatable, Decodable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct AssetRef: Sendable, Equatable, Decodable {
    public let id: String
    public let assetType: String
    public let fileName: String?
    /// In bytes. Older servers don't say.
    public let size: Int?

    public init(id: String, assetType: String, fileName: String? = nil, size: Int? = nil) {
        self.id = id
        self.assetType = assetType
        self.fileName = fileName
        self.size = size
    }
}

public struct Bookmark: Sendable, Equatable, Decodable, Identifiable {
    public let id: String
    public let createdAt: Date
    public let modifiedAt: Date?
    public let title: String?
    public let archived: Bool
    public let favourited: Bool
    public let note: String?
    public let summary: String?
    public let source: String?
    public let tags: [TagRef]
    public let content: BookmarkContent
    public let assets: [AssetRef]

    public init(id: String, createdAt: Date, modifiedAt: Date? = nil, title: String? = nil,
                archived: Bool = false, favourited: Bool = false, note: String? = nil,
                summary: String? = nil, source: String? = nil, tags: [TagRef] = [],
                content: BookmarkContent, assets: [AssetRef] = []) {
        self.id = id
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.title = title
        self.archived = archived
        self.favourited = favourited
        self.note = note
        self.summary = summary
        self.source = source
        self.tags = tags
        self.content = content
        self.assets = assets
    }

    private enum CodingKeys: String, CodingKey {
        case id, createdAt, modifiedAt, title, archived, favourited, note, summary, source, tags, content, assets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        modifiedAt = try c.decodeIfPresent(Date.self, forKey: .modifiedAt)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        favourited = try c.decodeIfPresent(Bool.self, forKey: .favourited) ?? false
        note = try c.decodeIfPresent(String.self, forKey: .note)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        tags = try c.decodeIfPresent([TagRef].self, forKey: .tags) ?? []
        content = try c.decode(BookmarkContent.self, forKey: .content)
        assets = try c.decodeIfPresent([AssetRef].self, forKey: .assets) ?? []
    }
}
