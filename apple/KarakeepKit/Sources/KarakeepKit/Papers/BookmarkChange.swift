import Foundation

/// What to change on a bookmark; only that is sent.
public struct BookmarkChange: Sendable, Equatable, Encodable {
    /// An empty one takes the title away.
    public var title: String?
    /// Notes only, and never empty: the server passes over one that is.
    public var text: String?
    public var summary: String?
    /// An empty one takes the note away.
    public var note: String?
    public var favourited: Bool?
    public var archived: Bool?
    // Links only: the server refuses these for a file.
    public var description: String?
    public var author: String?
    public var datePublished: Date?

    public init(title: String? = nil, summary: String? = nil, description: String? = nil, author: String? = nil,
                datePublished: Date? = nil, favourited: Bool? = nil, archived: Bool? = nil,
                note: String? = nil, text: String? = nil) {
        self.title = title
        self.summary = summary
        self.description = description
        self.author = author
        self.datePublished = datePublished
        self.favourited = favourited
        self.archived = archived
        self.note = note
        self.text = text
    }

    public var isEmpty: Bool { self == BookmarkChange() }

    private enum CodingKeys: String, CodingKey { case title, summary, description, author, datePublished, favourited, archived, note, text }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if title == "" { try c.encodeNil(forKey: .title) } else { try c.encodeIfPresent(title, forKey: .title) }
        try c.encodeIfPresent(text, forKey: .text)
        try c.encodeIfPresent(summary, forKey: .summary)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(author, forKey: .author)
        try c.encodeIfPresent(datePublished?.formatted(.iso8601), forKey: .datePublished)
        try c.encodeIfPresent(favourited, forKey: .favourited)
        try c.encodeIfPresent(archived, forKey: .archived)
        try c.encodeIfPresent(note, forKey: .note)
    }

    /// What `paper` can add to `bookmark`: blanks, and a title that is only a file name or the paper's number. Anything else
    /// there may be the reader's own words, and stays.
    public init(filling bookmark: Bookmark, from paper: ArxivPaper) {
        self.init()
        let own = Bookmark.clean(bookmark.title)
        switch bookmark.content {
        case .link(let link):
            if own.map(Self.isNumber) ?? (Bookmark.clean(link.title) != paper.title) { title = paper.title }
            if Bookmark.clean(link.description) == nil { description = Bookmark.clean(paper.abstract) }
            if Bookmark.clean(link.author) == nil { author = paper.byline }
            if link.datePublished == nil { datePublished = paper.published }
        case .asset(let asset):
            if own.map({ Self.isNumber($0) || $0 == Bookmark.clean(asset.fileName) }) ?? true { title = paper.title }
            if Bookmark.clean(bookmark.summary) == nil { summary = Bookmark.clean(paper.asSummary) }
        case .text, .unknown:
            break
        }
        // The server refuses a longer one.
        title = title.map { String($0.prefix(1000)) }
    }

    private static func isNumber(_ title: String) -> Bool {
        var name = title.lowercased()
        if name.hasPrefix("arxiv:") { name = String(name.dropFirst(6)).trimmingCharacters(in: .whitespaces) }
        if name.hasSuffix(".pdf") { name.removeLast(4) }
        return ArxivID(name) != nil
    }
}

extension ArxivPaper {
    /// The authors in one line. Some papers have thousands.
    public var byline: String? {
        guard !authors.isEmpty else { return nil }
        guard authors.count > 20 else { return authors.joined(separator: ", ") }
        return authors.prefix(20).joined(separator: ", ") + " and \(authors.count - 20) others"
    }

    /// The whole of it as text, for a bookmark with nowhere else to put it.
    public var asSummary: String {
        let date = published?.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB"), timeZone: .gmt)
            .day().month(.wide).year())
        let heading = [byline, date].compactMap(\.self).joined(separator: " · ")
        return [heading, abstract].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

extension Bookmark {
    /// The paper this was saved from, going by its address. An uploaded file has none, and is known only by its first page.
    public var arxivID: ArxivID? {
        switch content {
        case .link(let link): ArxivID(url: link.url)
        case .asset(let asset) where kind == .pdf: asset.sourceUrl.flatMap(URL.init(string:)).flatMap(ArxivID.init(url:))
        default: nil
        }
    }
}
