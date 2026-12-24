import Foundation

/// The number of a paper on arXiv, such as 1706.03762 or hep-th/9711200, and the version if one was named.
public struct ArxivID: Sendable, Hashable, Codable {
    public let number: String
    public let version: Int?

    /// From "1706.03762", "1706.03762v7" or "hep-th/9711200v3"; nil for anything else.
    public init?(_ text: String) {
        let pattern = /(\d{4}\.\d{4,5}|[a-zA-Z]+(?:-[a-zA-Z]+)?(?:\.[a-zA-Z]{2})?\/\d{7})(?:v([1-9]\d{0,3}))?/
        guard let match = text.wholeMatch(of: pattern) else { return nil }
        let number = String(match.1)
        guard Self.hasMonth(number) else { return nil }
        self.number = number
        version = match.2.flatMap { Int($0) }
    }

    /// From an address of the paper in any of its forms: abstract, HTML or PDF.
    public init?(url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased()), let host = url.host()?.lowercased(),
              host == "arxiv.org" || ["www.arxiv.org", "export.arxiv.org"].contains(host) else { return nil }
        let parts = url.path().split(separator: "/").map(String.init)
        guard let form = parts.first, ["abs", "pdf", "html"].contains(form), (2...3).contains(parts.count) else { return nil }
        var name = parts.dropFirst().joined(separator: "/")
        if form == "pdf", name.lowercased().hasSuffix(".pdf") { name.removeLast(4) }
        self.init(name)
    }

    /// From the stamp arXiv prints up the side of a first page: "arXiv:1706.03762v7 [cs.CL] 2 Aug 2023". The version and
    /// the subject or date have to be there too, as a reference to another paper has neither.
    public init?(stampIn page: String) {
        let stamp = /arXiv:\s*([A-Za-z.\-]+\/\d{7}v\d+|\d{4}\.\d{4,5}v\d+)\s+(?:\[[A-Za-z.\-]+\]\s+)?\d{1,2}\s+[A-Z][a-z]{2}\s+\d{4}/
        guard let match = page.firstMatch(of: stamp) else { return nil }
        self.init(String(match.1))
    }

    public var name: String { version.map { "\(number)v\($0)" } ?? number }
    public var abstractURL: URL { URL(string: "https://arxiv.org/abs/\(name)")! }
    public var htmlURL: URL { URL(string: "https://arxiv.org/html/\(name)")! }
    public var pdfURL: URL { URL(string: "https://arxiv.org/pdf/\(name)")! }

    private static func hasMonth(_ number: String) -> Bool {
        let digits = number.split(separator: "/").last ?? ""
        return (1...12).contains(Int(digits.dropFirst(2).prefix(2)) ?? 0)
    }
}
