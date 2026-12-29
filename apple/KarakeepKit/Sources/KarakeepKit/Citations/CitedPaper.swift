import Foundation

/// The paper that a reference means, as arXiv or Semantic Scholar has it.
public struct CitedPaper: Sendable, Equatable {
    public enum Summary: Sendable, Equatable {
        /// Semantic Scholar's own sentence.
        case semanticScholar(String)
        /// The first two sentences of the abstract.
        case abstract(String)

        init?(abstract: String) {
            var sentences: [String] = []
            let text = abstract.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, stop in
                if let sentence = sentence?.worded { sentences.append(sentence) }
                stop = sentences.count == 2
            }
            guard !sentences.isEmpty else { return nil }
            self = .abstract(sentences.joined(separator: " "))
        }
    }

    public let title: String
    public let authors: [String]
    public let year: Int?
    public let summary: Summary?
    /// arXiv's page of the paper, else its DOI's, else Semantic Scholar's.
    public let address: URL
    public let semanticScholar: URL?

    public init(title: String, authors: [String], year: Int?, summary: Summary?, address: URL, semanticScholar: URL?) {
        self.title = title
        self.authors = authors
        self.year = year
        self.summary = summary
        self.address = address
        self.semanticScholar = semanticScholar
    }
}
