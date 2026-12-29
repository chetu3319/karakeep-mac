import Foundation

public enum LookupError: Error, Equatable {
    /// Offline, or asked too often.
    case unavailable
}

public protocol CitedPaperFinding: Sendable {
    /// Nil if the paper isn't found.
    func paper(for reference: Reference) async throws(LookupError) -> CitedPaper?
}

/// Asks arXiv and Semantic Scholar, neither with a key or a name. Only the cited paper's number, DOI or title is sent.
/// Answers are kept until the app quits.
public actor CitedPapers: CitedPaperFinding {
    private static let api = "https://api.semanticscholar.org/graph/v1/paper/"
    private static let fields = "fields=title,year,authors,abstract,tldr,url,externalIds"

    private let arxiv: any ArxivProviding
    private let session: URLSession
    private let pause: @Sendable (Duration) async -> Void
    private var known: [Reference: CitedPaper?] = [:]

    public init(arxiv: any ArxivProviding, session: URLSession = CitedPapers.quietSession,
                pause: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }) {
        self.arxiv = arxiv
        self.session = session
        self.pause = pause
    }

    /// Leaves nothing of what was asked on the disk.
    public static let quietSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    public func paper(for reference: Reference) async throws(LookupError) -> CitedPaper? {
        if let answer = known[reference] { return answer }
        let answer = try await find(reference)
        known[reference] = .some(answer)
        return answer
    }

    private func find(_ reference: Reference) async throws(LookupError) -> CitedPaper? {
        var arxivIsDown = false
        if let id = reference.arxiv {
            async let asked = scholar("ARXIV:" + Self.escaped(id.name))
            let details: ArxivPaper?
            do { details = try await arxiv.paper(id) } catch {
                details = nil
                arxivIsDown = true
            }
            let scholar: ScholarPaper?, refusal: LookupError?
            do { (scholar, refusal) = (try await asked, nil) } catch { (scholar, refusal) = (nil, .unavailable) }
            if let details, reference.names(title: details.title, authors: details.authors) {
                return CitedPaper(title: details.title, authors: details.authors,
                                  year: details.published.map { Calendar(identifier: .gregorian).component(.year, from: $0) },
                                  summary: scholar?.sentence ?? .init(abstract: details.abstract),
                                  address: id.abstractURL, semanticScholar: scholar?.page)
            }
            if let scholar, reference.names(title: scholar.title, authors: scholar.names) { return scholar.paper(at: id.abstractURL) }
            if let refusal { throw refusal }
        }
        if let doi = reference.doi, let scholar = try await scholar("DOI:" + Self.escaped(doi)),
           reference.names(title: scholar.title, authors: scholar.names), let paper = scholar.paper() { return paper }
        if let title = reference.title,
           // Its search finds nothing for a word with a hyphen.
           let scholar = try await scholar("search/match", query: "query=\(Self.escaped(title.replacing(/[-‐–]/, with: " ")))&"),
           reference.prints(title: scholar.title, year: scholar.year, authors: scholar.names), let paper = scholar.paper() { return paper }
        // arXiv may have had it.
        if arxivIsDown { throw .unavailable }
        return nil
    }

    // MARK: Semantic Scholar

    private struct ScholarPaper: Decodable {
        struct Author: Decodable { let name: String? }
        struct Short: Decodable { let text: String? }
        struct Numbers: Decodable {
            let arxiv: String?, doi: String?
            enum CodingKeys: String, CodingKey { case arxiv = "ArXiv", doi = "DOI" }
        }
        let title: String
        let year: Int?
        let authors: [Author]?
        let abstract: String?
        let tldr: Short?
        let url: String?
        let externalIds: Numbers?

        var names: [String] { authors?.compactMap { $0.name?.worded } ?? [] }
        var page: URL? { url.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil } }
        var sentence: CitedPaper.Summary? { (tldr?.text?.worded).map { .semanticScholar($0) } }

        func paper(at address: URL? = nil) -> CitedPaper? {
            let doi = externalIds?.doi?.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed).flatMap { URL(string: "https://doi.org/\($0)") }
            guard let address = address ?? externalIds?.arxiv.flatMap({ ArxivID($0) })?.abstractURL ?? doi ?? page else { return nil }
            return CitedPaper(title: title, authors: names, year: year, summary: sentence ?? abstract.flatMap { .init(abstract: $0) },
                              address: address, semanticScholar: page)
        }
    }

    private struct Matches: Decodable { let data: [ScholarPaper] }

    private func scholar(_ path: String, query: String = "") async throws(LookupError) -> ScholarPaper? {
        guard let url = URL(string: "\(Self.api)\(path)?\(query)\(Self.fields)") else { return nil }
        for isLast in [false, true] {
            guard let (data, response) = try? await session.data(from: url), let status = (response as? HTTPURLResponse)?.statusCode else {
                throw .unavailable
            }
            switch status {
            case 200:
                let decoder = JSONDecoder()
                return (try? decoder.decode(Matches.self, from: data))?.data.first ?? (try? decoder.decode(ScholarPaper.self, from: data))
            case 400, 404: return nil
            default: if !isLast { await pause(.seconds(1)) }
            }
        }
        throw .unavailable
    }

    private static func escaped(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "-._~").union(.alphanumerics.intersection(CharacterSet(charactersIn: "\u{0}"..."\u{7f}")))) ?? ""
    }
}
