import Foundation

/// What arXiv's API says of a paper.
public struct ArxivPaper: Sendable, Equatable, Codable {
    public var id: ArxivID
    public var title = ""
    public var abstract = ""
    public var authors: [String] = []
    public var published: Date?
    public var updated: Date?
    public var primarySubject: String?
    public var subjects: [String] = []
    public var comment: String?
    public var journal: String?
    public var doi: String?

    public static func request(for id: ArxivID) -> URL {
        URL(string: "https://export.arxiv.org/api/query?id_list=\(id.name)&max_results=1")!
    }

    /// The paper in a reply, or nil if it holds none. arXiv reports a bad number as an entry of its own, which has no paper's
    /// address and so is not taken for one.
    public init?(atom data: Data) {
        let reader = AtomReader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        guard parser.parse(), let paper = reader.paper, !paper.title.isEmpty else { return nil }
        self = paper
    }

    public init(id: ArxivID) { self.id = id }
}

private final class AtomReader: NSObject, XMLParserDelegate {
    private static let atom = "http://www.w3.org/2005/Atom"
    private static let arxiv = "http://arxiv.org/schemas/atom"
    var paper: ArxivPaper?
    private var path: [String] = []
    private var text = ""
    private var fields: [String: String] = [:]
    private var authors: [String] = []
    private var subjects: [String] = []
    private var primary: String?

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        path.append(name)
        text = ""
        guard path.count == 3, path[1] == "entry" else { return }
        if name == "category", namespaceURI == Self.atom, let term = attributes["term"] { subjects.append(term) }
        if name == "primary_category", namespaceURI == Self.arxiv { primary = attributes["term"] }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        defer {
            path.removeLast()
            text = ""
        }
        guard paper == nil, path.count >= 2, path[1] == "entry" else { return }
        let value = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if path.count == 4, path[2] == "author", name == "name", !value.isEmpty { authors.append(value) }
        if path.count == 3, !value.isEmpty { fields[name] = value }
        if path.count == 2 { finish() }
    }

    private func finish() {
        guard let address = fields["id"].flatMap(URL.init(string:)), let id = ArxivID(url: address) else { return }
        var paper = ArxivPaper(id: id)
        paper.title = fields["title"] ?? ""
        paper.abstract = fields["summary"] ?? ""
        paper.authors = authors
        paper.published = fields["published"].flatMap { try? Date($0, strategy: .iso8601) }
        paper.updated = fields["updated"].flatMap { try? Date($0, strategy: .iso8601) }
        paper.subjects = subjects
        paper.primarySubject = primary
        paper.comment = fields["comment"]
        paper.journal = fields["journal_ref"]
        paper.doi = fields["doi"]
        self.paper = paper
    }
}
