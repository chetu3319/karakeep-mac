import Foundation

/// A highlight in the list of all of them, with what is needed to say where it is from.
public struct QuotedHighlight: Sendable, Equatable, Identifiable {
    public var highlight: Highlight
    public let bookmarkTitle: String?
    public let bookmarkURL: URL?

    public var id: Highlight.ID { highlight.id }

    /// The bookmark's title, or its site.
    public var source: String {
        for name in [bookmarkTitle, bookmarkURL?.host()] {
            if let name, !name.allSatisfy(\.isWhitespace) { return name }
        }
        return "Untitled"
    }

    public init(highlight: Highlight, bookmarkTitle: String? = nil, bookmarkURL: URL? = nil) {
        self.highlight = highlight
        self.bookmarkTitle = bookmarkTitle
        self.bookmarkURL = bookmarkURL
    }
}

extension QuotedHighlight: Decodable {
    private enum CodingKeys: String, CodingKey { case bookmark }
    private struct Source: Decodable {
        let title: String?
        let url: String?
    }

    public init(from decoder: Decoder) throws {
        highlight = try Highlight(from: decoder)
        let source = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Source.self, forKey: .bookmark)
        bookmarkTitle = source?.title
        bookmarkURL = source?.url.flatMap { URL(string: $0) }
    }
}
