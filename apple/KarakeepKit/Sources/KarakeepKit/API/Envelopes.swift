import Foundation

/// The server wraps each listing under its own key; these map them onto `Page`.
struct BookmarksEnvelope: Decodable {
    let bookmarks: [Bookmark]
    let nextCursor: String?
}

struct TagsEnvelope: Decodable {
    let tags: [Tag]
    let nextCursor: String?
}

struct ListsEnvelope: Decodable {
    let lists: [BookmarkList]
}

struct AllHighlightsEnvelope: Decodable {
    let highlights: [QuotedHighlight]
    let nextCursor: String?
}

struct HighlightsEnvelope: Decodable {
    let highlights: [Highlight]
}
