import Foundation

public enum LookupError: Error, Equatable {
    /// Offline, or asked too often.
    case unavailable
}

public protocol CitedPaperFinding: Sendable {
    /// Nil if the paper isn't found. `meanwhile` is given one whose summary is still looked for.
    func paper(for reference: Reference, meanwhile: @escaping @Sendable (CitedPaper) async -> Void) async throws(LookupError) -> CitedPaper?
}

extension CitedPaperFinding {
    public func paper(for reference: Reference) async throws(LookupError) -> CitedPaper? { try await paper(for: reference) { _ in } }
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

    public func paper(for reference: Reference,
                      meanwhile: @escaping @Sendable (CitedPaper) async -> Void) async throws(LookupError) -> CitedPaper? {
        if let answer = known[reference] { return answer }
        let answer = try await find(reference, meanwhile)
        known[reference] = .some(answer)
        return answer
    }

    private func find(_ reference: Reference, _ meanwhile: @Sendable (CitedPaper) async -> Void) async throws(LookupError) -> CitedPaper? {
        var arxivIsDown = false
        if let id = reference.arxiv {
            switch await numbered(id, reference, meanwhile) {
            case .found(let paper): return paper
            case .refused: throw .unavailable
            case .unknown(let isDown): arxivIsDown = isDown
            }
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

    // MARK: By its arXiv number

    private enum Numbered { case found(CitedPaper), refused, unknown(arxivIsDown: Bool) }
    private enum Answer: Sendable {
        case arxiv(Result<ArxivPaper?, KarakeepError>), scholar(Result<ScholarPaper?, LookupError>)
    }

    /// Asks both at once and takes the first that has the paper, as arXiv can take ten seconds. Then it waits only for a summary.
    private func numbered(_ id: ArxivID, _ reference: Reference, _ meanwhile: @Sendable (CitedPaper) async -> Void) async -> Numbered {
        let (answers, reply) = AsyncStream.makeStream(of: Answer.self)
        let arxiv = arxiv
        // Not cancelled when the other is enough: arXiv's answers are kept on the disk.
        Task {
            do throws(KarakeepError) { reply.yield(.arxiv(.success(try await arxiv.paper(id)))) } catch { reply.yield(.arxiv(.failure(error))) }
        }
        let asking = Task {
            do throws(LookupError) {
                reply.yield(.scholar(.success(try await scholar("ARXIV:" + Self.escaped(id.name)))))
            } catch { reply.yield(.scholar(.failure(error))) }
        }
        defer { asking.cancel() }

        var details: ArxivPaper?, scholar: ScholarPaper?
        var arxivIsDown = false, isRefused = false, count = 0
        for await answer in answers {
            count += 1
            switch answer {
            case .arxiv(.success(let paper)): details = paper.flatMap { reference.names(title: $0.title, authors: $0.authors) ? $0 : nil }
            case .arxiv(.failure): arxivIsDown = true
            case .scholar(.success(let paper)): scholar = paper.flatMap { reference.names(title: $0.title, authors: $0.names) ? $0 : nil }
            case .scholar(.failure): isRefused = true
            }
            let isLast = count == 2
            if let details {
                let paper = CitedPaper(title: details.title, authors: details.authors,
                                       year: details.published.map { Calendar(identifier: .gregorian).component(.year, from: $0) },
                                       summary: isLast ? scholar?.sentence ?? .init(abstract: details.abstract) : nil,
                                       address: id.abstractURL, semanticScholar: scholar?.page)
                if isLast { return .found(paper) }
                await meanwhile(paper)
            } else if let paper = scholar?.paper(at: id.abstractURL) {
                if isLast || paper.summary != nil { return .found(paper) }
                await meanwhile(paper)
            }
            if isLast { return isRefused ? .refused : .unknown(arxivIsDown: arxivIsDown) }
        }
        // Nobody waits for it any more.
        return .refused
    }

    // MARK: Semantic Scholar

    private struct ScholarPaper: Decodable, Sendable {
        struct Author: Decodable, Sendable { let name: String? }
        struct Short: Decodable, Sendable { let text: String? }
        struct Numbers: Decodable, Sendable {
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
        for wait in [Duration.seconds(1), .seconds(3), nil] {
            guard let (data, response) = try? await session.data(from: url), let status = (response as? HTTPURLResponse)?.statusCode else {
                throw .unavailable
            }
            switch status {
            case 200:
                let decoder = JSONDecoder()
                return (try? decoder.decode(Matches.self, from: data))?.data.first ?? (try? decoder.decode(ScholarPaper.self, from: data))
            case 400, 404: return nil
            default: if let wait { await pause(wait) }
            }
        }
        throw .unavailable
    }

    private static func escaped(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "-._~").union(.alphanumerics.intersection(CharacterSet(charactersIn: "\u{0}"..."\u{7f}")))) ?? ""
    }
}
