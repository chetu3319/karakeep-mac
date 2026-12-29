import Foundation

public enum ExplainStyle: Sendable, Hashable { case plain, simpler, example }

/// Everything a model is told: the words to explain, and what is around them in the paper.
public struct ExplainRequest: Sendable, Equatable {
    public let selection: String
    public let before: String
    public let after: String
    public let title: String?
    public let abstract: String?
    /// PNG of the selected area, for equations, whose text is jumbled.
    public let picture: Data?

    public init(selection: String, before: String = "", after: String = "", title: String? = nil, abstract: String? = nil,
                picture: Data? = nil) {
        self.selection = selection
        self.before = before
        self.after = after
        self.title = title
        self.abstract = abstract
        self.picture = picture
    }

    /// Without what doesn't fit: first the text farthest from the selection, then the abstract, then the title. Nil if the
    /// selection alone is too long.
    public func trimmed(toCharacters limit: Int) -> ExplainRequest? {
        var room = limit - selection.count
        guard room >= 0 else { return nil }
        func take(_ part: String?) -> String? {
            guard let part, part.count <= room else { return nil }
            room -= part.count
            return part
        }
        let title = take(title), abstract = take(abstract)
        // Half each, and what one side doesn't need is the other's.
        let half = room / 2
        let first = min(before.count, max(half, room - after.count))
        return ExplainRequest(selection: selection, before: Self.end(of: before, first), after: Self.start(of: after, room - first),
                              title: title, abstract: abstract, picture: picture)
    }

    /// Whole words only.
    private static func end(of text: String, _ length: Int) -> String {
        guard text.count > length else { return text }
        let cut = text.index(text.endIndex, offsetBy: -length)
        if text[text.index(before: cut)].isWhitespace { return String(text[cut...]) }
        return text[cut...].firstIndex(where: \.isWhitespace).map { String(text[text.index(after: $0)...]) } ?? ""
    }

    private static func start(of text: String, _ length: Int) -> String {
        guard text.count > length else { return text }
        let cut = text.index(text.startIndex, offsetBy: length)
        if text[cut].isWhitespace { return String(text[..<cut]) }
        return text[..<cut].lastIndex(where: \.isWhitespace).map { String(text[..<$0]) } ?? ""
    }
}
