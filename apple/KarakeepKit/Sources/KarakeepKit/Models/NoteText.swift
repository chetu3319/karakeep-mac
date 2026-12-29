/// What is written on a bookmark that is a note.
public struct NoteText: Sendable, Equatable {
    /// Empty when it has none.
    public var title: String
    public var text: String

    public init(title: String = "", text: String) {
        self.title = title
        self.text = text
    }

    /// Nil for a link or a file.
    public init?(_ bookmark: Bookmark) {
        guard case .text(let content) = bookmark.content else { return nil }
        self.init(title: Bookmark.clean(bookmark.title) ?? "", text: content.text)
    }
}

extension Bookmark {
    func with(_ written: NoteText) -> Bookmark {
        var new = self
        new.title = Self.clean(written.title)
        new.content = .text(TextContent(text: written.text))
        return new
    }
}
