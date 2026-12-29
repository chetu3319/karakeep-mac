import Foundation

extension Bookmark {
    /// What sort of thing this bookmark is, which decides how it is drawn.
    public enum Kind: Sendable, Equatable {
        case article, link, pdf, image, file, note

        public var label: String {
            switch self {
            case .article: "Article"
            case .link: "Link"
            case .pdf: "PDF"
            case .image: "Image"
            case .file: "File"
            case .note: "Note"
            }
        }

        public var systemImage: String {
            switch self {
            case .article: "newspaper"
            case .link: "link"
            case .pdf: "doc.richtext"
            case .image: "photo"
            case .file: "doc"
            case .note: "note.text"
            }
        }
    }

    /// A link that names an author or a publication date is an article.
    public var kind: Kind {
        switch content {
        case .link(let link):
            Self.clean(link.author) != nil || link.datePublished != nil ? .article : .link
        case .text: .note
        case .asset(let asset):
            switch asset.assetType {
            case "pdf": .pdf
            case "image": .image
            default: .file
            }
        case .unknown: .file
        }
    }

    /// A non-empty line to show for this bookmark, whatever it carries.
    public var displayTitle: String {
        if let title = Self.clean(title) { return title }
        switch content {
        case .link(let link):
            if let crawled = Self.clean(link.title) { return crawled }
            return link.url.absoluteString
        case .text(let text):
            let line = text.text.split(whereSeparator: \.isNewline)
                .compactMap { Self.clean(String($0)) }.first
            if let line { return String(line.prefix(120)) }
        case .asset(let asset):
            if let name = Self.clean(asset.fileName) { return name }
        case .unknown:
            break
        }
        return "Untitled"
    }

    /// Host of a link bookmark: lowercased, without `www.` or a port.
    public var domain: String? {
        guard case .link(let link) = content, var host = link.url.host?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host.isEmpty ? nil : host
    }

    /// Under its title in a list: where a link is from, or what anything else is. A file is known by its type.
    public var origin: String {
        if let domain { return domain }
        if kind == .file, case .asset(let asset) = content, let name = asset.fileName {
            let type = (name as NSString).pathExtension
            if !type.isEmpty, type.count <= 5 { return type }
        }
        return kind.label
    }

    /// The saved picture of a link, or the image itself.
    public var pictureAssetID: String? {
        switch content {
        // Every page of arXiv has the same picture, its logo.
        case .link(let link): arxivID == nil ? Self.clean(link.imageAssetId) : nil
        case .asset(let asset) where kind == .image: asset.assetId
        default: nil
        }
    }

    /// What stands for a bookmark in the list.
    public struct Thumbnail: Sendable, Hashable {
        public let assetID: String
        /// A picture of a page, which is known by its top.
        public let isPage: Bool

        public init(assetID: String, isPage: Bool = false) {
            self.assetID = assetID
            self.isPage = isPage
        }
    }

    /// Its picture, or for a PDF the one Karakeep makes of the first page.
    public var thumbnail: Thumbnail? {
        if let id = pictureAssetID { return Thumbnail(assetID: id) }
        guard kind == .pdf, let page = assets.first(where: { $0.assetType == "assetScreenshot" }) else { return nil }
        return Thumbnail(assetID: page.id, isPage: true)
    }

    static func clean(_ string: String?) -> String? {
        guard let trimmed = string?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
