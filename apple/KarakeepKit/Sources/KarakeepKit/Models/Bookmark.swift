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
    public var title: String?
    public let archived: Bool
    public let favourited: Bool
    public var note: String?
    public let summary: String?
    public let source: String?
    public let tags: [TagRef]
    public var content: BookmarkContent
    public let assets: [AssetRef]
    /// "pending" until Karakeep has given it its tags.
    public let taggingStatus: String?
    /// Whose it is: in a shared list, another person's.
    public let ownerID: String?

    public init(id: String, createdAt: Date, modifiedAt: Date? = nil, title: String? = nil,
                archived: Bool = false, favourited: Bool = false, note: String? = nil,
                summary: String? = nil, source: String? = nil, tags: [TagRef] = [],
                content: BookmarkContent, assets: [AssetRef] = [], taggingStatus: String? = nil, ownerID: String? = nil) {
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
        self.taggingStatus = taggingStatus
        self.ownerID = ownerID
    }

    private enum CodingKeys: String, CodingKey {
        case id, createdAt, modifiedAt, title, archived, favourited, note, summary, source, tags, content, assets, taggingStatus
        case ownerID = "userId"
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
        taggingStatus = try? c.decodeIfPresent(String.self, forKey: .taggingStatus)
        ownerID = try? c.decodeIfPresent(String.self, forKey: .ownerID)
    }
}

extension Bookmark {
    /// The same bookmark, but for what is given. An empty note is none.
    func with(favourited: Bool? = nil, archived: Bool? = nil, note: String? = nil, tags: [TagRef]? = nil) -> Bookmark {
        Bookmark(id: id, createdAt: createdAt, modifiedAt: modifiedAt, title: title, archived: archived ?? self.archived,
                 favourited: favourited ?? self.favourited, note: note ?? self.note, summary: summary, source: source,
                 tags: tags ?? self.tags,
                 content: content, assets: assets, taggingStatus: taggingStatus, ownerID: ownerID)
    }

    /// The server has yet to fetch the page, and will then set the link's details or turn it into a file.
    var isBeingRead: Bool {
        guard case .link(let link) = content else { return false }
        return link.crawlStatus == "pending"
    }
}
