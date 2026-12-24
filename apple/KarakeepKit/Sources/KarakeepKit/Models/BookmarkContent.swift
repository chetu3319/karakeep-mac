import Foundation

public struct LinkContent: Sendable, Equatable, Decodable {
    public let url: URL
    public let title: String?
    public let description: String?
    public let imageAssetId: String?
    public let favicon: URL?
    public let author: String?
    public let publisher: String?
    public let datePublished: Date?
    /// "pending" until the server has read the page, which then sets the fields above.
    public let crawlStatus: String?

    public init(url: URL, title: String? = nil, description: String? = nil, imageAssetId: String? = nil,
                favicon: URL? = nil, author: String? = nil, publisher: String? = nil,
                datePublished: Date? = nil, crawlStatus: String? = nil) {
        self.url = url
        self.title = title
        self.description = description
        self.imageAssetId = imageAssetId
        self.favicon = favicon
        self.author = author
        self.publisher = publisher
        self.datePublished = datePublished
        self.crawlStatus = crawlStatus
    }

    private enum CodingKeys: String, CodingKey {
        case url, title, description, imageAssetId, favicon, author, publisher, datePublished, crawlStatus
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = try c.decode(URL.self, forKey: .url)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        imageAssetId = try c.decodeIfPresent(String.self, forKey: .imageAssetId)
        // A malformed or empty favicon must not fail the whole bookmark (and page).
        favicon = (try? c.decodeIfPresent(String.self, forKey: .favicon)).flatMap { $0 }.flatMap {
            $0.isEmpty ? nil : URL(string: $0)
        }
        author = try c.decodeIfPresent(String.self, forKey: .author)
        publisher = try c.decodeIfPresent(String.self, forKey: .publisher)
        // Nor may a malformed date.
        datePublished = (try? c.decodeIfPresent(Date.self, forKey: .datePublished)).flatMap { $0 }
        crawlStatus = try? c.decodeIfPresent(String.self, forKey: .crawlStatus)
    }
}

public struct TextContent: Sendable, Equatable, Decodable {
    public let text: String

    public init(text: String) { self.text = text }
}

public struct AssetContent: Sendable, Equatable, Decodable {
    public let assetType: String
    public let assetId: String
    public let fileName: String?
    /// Where the file came from, if it was saved as a link.
    public let sourceUrl: String?

    public init(assetType: String, assetId: String, fileName: String? = nil, sourceUrl: String? = nil) {
        self.assetType = assetType
        self.assetId = assetId
        self.fileName = fileName
        self.sourceUrl = sourceUrl
    }
}

public enum BookmarkContent: Sendable, Equatable, Decodable {
    case link(LinkContent)
    case text(TextContent)
    case asset(AssetContent)
    case unknown(type: String)

    private enum CodingKeys: String, CodingKey { case type }

    public init(from decoder: Decoder) throws {
        let type = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .type)
        switch type {
        case "link": self = .link(try LinkContent(from: decoder))
        case "text": self = .text(try TextContent(from: decoder))
        case "asset": self = .asset(try AssetContent(from: decoder))
        default: self = .unknown(type: type)
        }
    }
}
