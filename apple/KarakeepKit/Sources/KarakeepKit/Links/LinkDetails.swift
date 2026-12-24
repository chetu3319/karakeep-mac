import Foundation

/// What a web page says about itself, for the parts Karakeep has not saved.
public struct LinkDetails: Sendable, Equatable, Codable {
    public var title: String?
    /// Encoded image bytes.
    public var picture: Data?
    /// Encoded image bytes of the site's icon.
    public var icon: Data?

    public init(title: String? = nil, picture: Data? = nil, icon: Data? = nil) {
        self.title = title
        self.picture = picture
        self.icon = icon
    }

    /// Only the parts `bookmark` lacks: a value saved in Karakeep always wins. Nil when none are left.
    func filling(_ bookmark: Bookmark) -> LinkDetails? {
        guard case .link(let link) = bookmark.content else { return nil }
        let filling = LinkDetails(title: bookmark.savedLinkTitle == nil ? Bookmark.clean(title) : nil,
                                  picture: Bookmark.clean(link.imageAssetId) == nil ? picture : nil,
                                  icon: link.favicon == nil ? icon : nil)
        return filling == LinkDetails() ? nil : filling
    }
}

extension Bookmark {
    /// `displayTitle`, but a link with no saved title takes the found one before falling back to its address.
    public func displayTitle(filledFrom details: LinkDetails?) -> String {
        details?.filling(self)?.title ?? displayTitle
    }

    /// The web address to look at, if this is a link on the web with a title, picture or site icon missing.
    var addressToFill: URL? {
        // A paper's details come from arXiv.
        guard case .link(let link) = content, arxivID == nil,
              ["http", "https"].contains(link.url.scheme?.lowercased()), link.url.host?.isEmpty == false,
              savedLinkTitle == nil || Self.clean(link.imageAssetId) == nil || link.favicon == nil
        else { return nil }
        return link.url
    }

    fileprivate var savedLinkTitle: String? {
        guard case .link(let link) = content else { return nil }
        return Self.clean(title) ?? Self.clean(link.title)
    }
}
