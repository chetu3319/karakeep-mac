import Foundation

public enum HighlightColor: String, Sendable, Equatable, Decodable, CaseIterable {
    case yellow, red, green, blue

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = HighlightColor(rawValue: raw) ?? .yellow
    }
}

public struct Highlight: Sendable, Equatable, Decodable, Identifiable {
    public let id: String
    public let bookmarkId: String
    public let startOffset: Int
    public let endOffset: Int
    public let color: HighlightColor
    public let text: String?
    public let note: String?
    public let createdAt: Date?

    public init(id: String, bookmarkId: String, startOffset: Int, endOffset: Int,
                color: HighlightColor = .yellow, text: String? = nil, note: String? = nil,
                createdAt: Date? = nil) {
        self.id = id
        self.bookmarkId = bookmarkId
        self.startOffset = startOffset
        self.endOffset = endOffset
        self.color = color
        self.text = text
        self.note = note
        self.createdAt = createdAt
    }
}
