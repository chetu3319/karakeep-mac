import Foundation

public struct Tag: Sendable, Equatable, Decodable, Identifiable {
    public let id: String
    public let name: String
    public let numBookmarks: Int?

    public init(id: String, name: String, numBookmarks: Int? = nil) {
        self.id = id
        self.name = name
        self.numBookmarks = numBookmarks
    }
}
