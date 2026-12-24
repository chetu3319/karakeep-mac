import Foundation

public enum HighlightColor: String, Sendable, Equatable, Codable, CaseIterable {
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
    /// The text either side of the quote. Servers before 0.35 don't keep it.
    public let prefix: String?
    public let suffix: String?

    public init(id: String, bookmarkId: String, startOffset: Int, endOffset: Int,
                color: HighlightColor = .yellow, text: String? = nil, note: String? = nil,
                createdAt: Date? = nil, prefix: String? = nil, suffix: String? = nil) {
        self.id = id
        self.bookmarkId = bookmarkId
        self.startOffset = startOffset
        self.endOffset = endOffset
        self.color = color
        self.text = text
        self.note = note
        self.createdAt = createdAt
        self.prefix = prefix
        self.suffix = suffix
    }
}

/// A highlight to be made.
public struct NewHighlight: Sendable, Equatable, Encodable {
    public let bookmarkId: String
    public let startOffset: Int
    public let endOffset: Int
    public var color: HighlightColor
    public let text: String?
    public var note: String?
    public let prefix: String?
    public let suffix: String?

    public init(bookmarkId: String, startOffset: Int, endOffset: Int, color: HighlightColor, text: String?,
                note: String?, prefix: String? = nil, suffix: String? = nil) {
        self.bookmarkId = bookmarkId
        self.startOffset = startOffset
        self.endOffset = endOffset
        self.color = color
        self.text = text
        self.note = note
        self.prefix = prefix
        self.suffix = suffix
    }

    private enum CodingKeys: String, CodingKey {
        case bookmarkId, startOffset, endOffset, color, text, note, prefix, suffix
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(bookmarkId, forKey: .bookmarkId)
        try c.encode(startOffset, forKey: .startOffset)
        try c.encode(endOffset, forKey: .endOffset)
        try c.encode(color, forKey: .color)
        // The server wants these two keys even when there is nothing to put in them.
        try c.encode(text, forKey: .text)
        try c.encode(note, forKey: .note)
        try c.encodeIfPresent(prefix, forKey: .prefix)
        try c.encodeIfPresent(suffix, forKey: .suffix)
    }
}

/// What to change on a highlight; only that is sent.
public struct HighlightChange: Sendable, Equatable, Encodable {
    public var color: HighlightColor?
    /// Nil leaves the note alone; `.some(nil)` removes it.
    public var note: String??

    public init(color: HighlightColor? = nil, note: String?? = nil) {
        self.color = color
        self.note = note
    }

    public var isEmpty: Bool { color == nil && note == nil }

    private enum CodingKeys: String, CodingKey { case color, note }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(color, forKey: .color)
        if let note { try c.encode(note, forKey: .note) }
    }
}
