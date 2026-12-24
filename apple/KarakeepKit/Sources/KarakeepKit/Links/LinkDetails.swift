import Foundation

/// What a web page says about itself, for the parts Karakeep has not saved.
public struct LinkDetails: Sendable, Equatable, Codable {
    public var title: String?
    /// Encoded image bytes.
    public var picture: Data?
    /// Encoded image bytes of the site's icon.
    public var icon: Data?
    /// Who made a video.
    public var author: String?
    /// What a social post says.
    public var post: PostDetails?
    /// The page or its site's own lookup did not answer, so asking again soon may give more.
    var isPartial = false

    public init(title: String? = nil, picture: Data? = nil, icon: Data? = nil, author: String? = nil,
                post: PostDetails? = nil) {
        self.title = title
        self.picture = picture
        self.icon = icon
        self.author = author
        self.post = post
    }

    /// Only the parts `bookmark` lacks: a value saved in Karakeep always wins. The icon and a post have no saved
    /// counterpart to show, so they stay. Nil when nothing is left.
    func filling(_ bookmark: Bookmark) -> LinkDetails? {
        guard case .link(let link) = bookmark.content else { return nil }
        let filling = LinkDetails(title: bookmark.savedLinkTitle == nil ? Bookmark.clean(title) : nil,
                                  picture: Bookmark.clean(link.imageAssetId) == nil ? picture : nil,
                                  icon: icon, author: Bookmark.clean(link.author) == nil ? author : nil, post: post)
        return filling == LinkDetails() ? nil : filling
    }
}

extension Bookmark {
    /// `displayTitle`, but a link with no saved title takes the found one before falling back to its address.
    public func displayTitle(filledFrom details: LinkDetails?) -> String {
        details?.filling(self)?.title ?? displayTitle
    }

    /// The video this link is of, if its site's player can be shown.
    public var video: VideoLink? {
        guard case .link(let link) = content else { return nil }
        return VideoLink(link.url)
    }

    /// The social post this link is of.
    public var post: PostLink? {
        guard case .link(let link) = content else { return nil }
        return PostLink(link.url)
    }

    /// The web address to look at, if this is a link on the web. There is always its site's icon to find.
    var addressToFill: URL? {
        // A paper's details come from arXiv.
        guard case .link(let link) = content, arxivID == nil,
              ["http", "https"].contains(link.url.scheme?.lowercased()), link.url.host?.isEmpty == false
        else { return nil }
        return link.url
    }

    /// Whether the page itself must be read, or the saved icon is all there is to fetch.
    var needsPage: Bool {
        guard case .link(let link) = content else { return false }
        return savedLinkTitle == nil || Self.clean(link.imageAssetId) == nil || link.favicon == nil || post != nil
            || (video != nil && Self.clean(link.author) == nil)
    }

    fileprivate var savedLinkTitle: String? {
        guard case .link(let link) = content else { return nil }
        return Self.clean(title) ?? Self.clean(link.title)
    }
}
