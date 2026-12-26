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

/// Which tag is meant: one there is, or one that may have to be made.
public enum TagChoice: Sendable, Equatable {
    case id(Tag.ID)
    case name(String)
}

extension TagRef {
    /// One made here, which the server has yet to give an id.
    public init?(named text: String) {
        let name = Self.clean(text)
        guard !name.isEmpty else { return nil }
        self.init(id: Self.unsaved + name, name: name)
    }

    /// The name as Karakeep would store it: no "#" before it, nor space around it.
    public static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "#" }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isUnsaved: Bool { id.hasPrefix(Self.unsaved) }
    var choice: TagChoice { isUnsaved ? .name(name) : .id(id) }

    /// No id of the server's has a space.
    private static let unsaved = "unsaved "
}
