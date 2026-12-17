import Foundation

/// Counts from `GET /api/v1/users/me/stats`. Other keys in the reply are ignored.
public struct UserStats: Decodable, Sendable, Equatable {
    public let numBookmarks: Int
    public let numFavorites: Int
    public let numArchived: Int
    public let numTags: Int
    public let numLists: Int
    public let numHighlights: Int

    public init(numBookmarks: Int, numFavorites: Int, numArchived: Int,
                numTags: Int, numLists: Int, numHighlights: Int) {
        self.numBookmarks = numBookmarks
        self.numFavorites = numFavorites
        self.numArchived = numArchived
        self.numTags = numTags
        self.numLists = numLists
        self.numHighlights = numHighlights
    }
}
