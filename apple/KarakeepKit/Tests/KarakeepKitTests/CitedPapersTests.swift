import Foundation
import os
import Testing
@testable import KarakeepKit

/// arXiv, as far as a citation asks it.
private struct StandInArxiv: ArxivProviding {
    var answer: Result<ArxivPaper?, KarakeepError> = .success(nil)
    var wait: @Sendable () async -> Void = {}
    let asked = OSAllocatedUnfairLock(initialState: [String]())

    func paper(_ id: ArxivID) async throws(KarakeepError) -> ArxivPaper? {
        asked.withLock { $0.append(id.name) }
        await wait()
        return try answer.get()
    }
    func pdf(_ id: ArxivID) async throws(KarakeepError) -> ArxivPDF { throw .paperUnavailable }
    func dropPDF(_ id: ArxivID) async {}
}

/// Holds whoever waits at it until it is opened.
private actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func wait() async { if !isOpen { await withCheckedContinuation { waiting.append($0) } } }
    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

private func reply(_ title: String, year: Int = 2017, authors: [String] = ["Ada One"], abstract: String? = nil, tldr: String? = nil,
                   ids: [String: Any] = [:]) -> Data {
    var paper: [String: Any] = ["paperId": "p1", "url": "https://www.semanticscholar.org/paper/p1", "title": title, "year": year,
                                "externalIds": ids.merging(["CorpusId": 1]) { first, _ in first }, "authors": authors.map { ["authorId": "1", "name": $0] }]
    paper["abstract"] = abstract ?? NSNull()
    paper["tldr"] = tldr.map { ["model": "tldr@v2.0.0", "text": $0] } ?? NSNull()
    return try! JSONSerialization.data(withJSONObject: paper)
}

private func matched(_ paper: Data) -> Data { Data("{\"data\": [".utf8) + paper + Data("]}".utf8) }

extension ClientTests {
    /// The stub protocol is shared, so these run within the serialized client suite.
    @Suite struct CitedPapersTests {
        private let pauses = OSAllocatedUnfairLock(initialState: [Duration]())
        private var attention: ArxivPaper {
            var paper = ArxivPaper(id: ArxivID("1706.03762")!)
            paper.title = "Attention Is All You Need"
            paper.authors = ["Ashish Vaswani", "Noam Shazeer"]
            paper.abstract = "The first sentence. The second one. The third."
            paper.published = Date(timeIntervalSince1970: 1_497_300_000)
            return paper
        }
        private let withNumber = Reference("Ashish Vaswani. Attention is all you need. arXiv:1706.03762, 2017.")
        private let withTitle = Reference("Ada One. A good title of a paper. Journal, 2017.")

        private func papers(_ arxiv: StandInArxiv = StandInArxiv()) -> CitedPapers {
            CitedPapers(arxiv: arxiv, session: .stubbed()) { [pauses] pause in pauses.withLock { $0.append(pause) } }
        }

        /// One answer after another; the last stays.
        private func answer(_ replies: (Int, Data)...) {
            let left = OSAllocatedUnfairLock(initialState: replies)
            StubURLProtocol.setHandler { request in
                let (status, body) = left.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] }
                return stubResponse(request.url!, status: status, body: body)
            }
        }

        private var addresses: [String] { StubURLProtocol.requests.compactMap { $0.url?.absoluteString } }
        private let fields = "fields=title,year,authors,abstract,tldr,url,externalIds"

        private func papers(_ arxiv: StandInArxiv, pause: @escaping @Sendable () async -> Void) -> CitedPapers {
            CitedPapers(arxiv: arxiv, session: .stubbed()) { _ in await pause() }
        }

        @Test func arxivFirstAndTheSummaryLater() async throws {
            let arxiv = StandInArxiv(answer: .success(attention)), gate = Gate()
            answer((429, Data()), (200, reply("Attention is All you Need", authors: ["A. Vaswani"], abstract: "x", tldr: "A new network.")))
            let early = OSAllocatedUnfairLock(initialState: [CitedPaper]())
            // Semantic Scholar is asked again only once arXiv's answer is shown.
            let paper = try await papers(arxiv) { await gate.wait() }.paper(for: withNumber) { paper in
                early.withLock { $0.append(paper) }
                await gate.open()
            }
            let address = URL(string: "https://arxiv.org/abs/1706.03762")!
            #expect(early.withLock { $0 } == [CitedPaper(title: "Attention Is All You Need", authors: ["Ashish Vaswani", "Noam Shazeer"], year: 2017,
                                                         summary: nil, address: address, semanticScholar: nil)])
            #expect(paper == CitedPaper(title: "Attention Is All You Need", authors: ["Ashish Vaswani", "Noam Shazeer"], year: 2017,
                                        summary: .semanticScholar("A new network."), address: address,
                                        semanticScholar: URL(string: "https://www.semanticscholar.org/paper/p1")))
            #expect(arxiv.asked.withLock { $0 } == ["1706.03762"])
            #expect(addresses.first == "https://api.semanticscholar.org/graph/v1/paper/ARXIV:1706.03762?\(fields)")
        }

        @Test func semanticScholarFirstIsNotKeptWaiting() async throws {
            let gate = Gate()
            answer((200, reply("Attention is All you Need", authors: ["A. Vaswani"], tldr: "A new network.")))
            let paper = try await papers(StandInArxiv(answer: .success(attention), wait: { await gate.wait() })).paper(for: withNumber)
            #expect(paper?.authors == ["A. Vaswani"] && paper?.summary == .semanticScholar("A new network."))
            #expect(paper?.address.absoluteString == "https://arxiv.org/abs/1706.03762")
            await gate.open()
        }

        @Test func semanticScholarFirstWithoutASummaryWaitsForTheAbstract() async throws {
            let gate = Gate()
            answer((200, reply("Attention is All you Need", authors: ["A. Vaswani"])))
            let papers = papers(StandInArxiv(answer: .success(attention), wait: { await gate.wait() }))
            let early = OSAllocatedUnfairLock(initialState: [CitedPaper]())
            let paper = try await papers.paper(for: withNumber) { paper in
                early.withLock { $0.append(paper) }
                await gate.open()
            }
            #expect(early.withLock { $0.map(\.authors) } == [["A. Vaswani"]])
            #expect(paper?.summary == .abstract("The first sentence. The second one."))
        }

        @Test func anOldNumberKeepsItsSlash() async throws {
            var old = attention
            old.id = ArxivID("hep-ph/0405247")!
            answer((404, Data("{}".utf8)))
            let paper = try await papers(StandInArxiv(answer: .success(old))).paper(for: Reference("A. Vaswani, hep-ph/0405247."))
            #expect(paper?.address.absoluteString == "https://arxiv.org/abs/hep-ph/0405247")
            #expect(addresses.first?.contains("/ARXIV:hep-ph%2F0405247?") == true)
        }

        @Test func withoutASummaryTheAbstractsFirstTwoSentences() async throws {
            answer((200, reply("Attention is All you Need")))
            let papers = papers(StandInArxiv(answer: .success(attention)))
            #expect(try await papers.paper(for: withNumber)?.summary == .abstract("The first sentence. The second one."))
            answer((200, matched(reply("A Good Title of a Paper", abstract: "One. Two. Three."))))
            #expect(try await papers.paper(for: withTitle)?.summary == .abstract("One. Two."))
        }

        @Test func withNeitherThereIsNone() async throws {
            answer((200, matched(reply("A Good Title of a Paper"))))
            let paper = try #require(try await papers().paper(for: withTitle))
            #expect(paper.summary == nil && paper.address.absoluteString == "https://www.semanticscholar.org/paper/p1")
        }

        @Test func oneOfTheTwoIsEnoughForANumber() async throws {
            answer((429, Data()))
            #expect(try await papers(StandInArxiv(answer: .success(attention))).paper(for: withNumber)?.summary
                == .abstract("The first sentence. The second one."))
            answer((200, reply("Attention is All you Need", authors: ["A. Vaswani"], tldr: "A new network.")))
            let paper = try await papers(StandInArxiv(answer: .failure(.paperUnavailable))).paper(for: withNumber)
            #expect(paper?.summary == .semanticScholar("A new network.") && paper?.address.absoluteString == "https://arxiv.org/abs/1706.03762")
        }

        @Test func aDOIComesBeforeTheTitle() async throws {
            answer((200, reply("A Good Title of a Paper", ids: ["DOI": "10.1000/x(1)"])))
            let paper = try await papers().paper(for: Reference("Ada One. A good title of a paper. 2017. doi:10.1000/x(1)."))
            #expect(paper?.address.absoluteString == "https://doi.org/10.1000/x(1)")
            #expect(addresses == ["https://api.semanticscholar.org/graph/v1/paper/DOI:10.1000%2Fx%281%29?\(fields)"])
        }

        @Test func aNumberOfAnotherPaperIsNotTaken() async throws {
            // Misprinted: arXiv has a paper of that number, by others and about something else.
            var other = attention
            other.title = "Something else"
            other.authors = ["Bo Two"]
            answer((404, Data()), (200, matched(reply("Attention is all you need", authors: ["Ashish Vaswani"], ids: ["ArXiv": "1706.03762"]))))
            let paper = try await papers(StandInArxiv(answer: .success(other))).paper(for: withNumber)
            #expect(paper?.title == "Attention is all you need" && paper?.address.absoluteString == "https://arxiv.org/abs/1706.03762")
        }

        @Test func onlyTheTitleIsSentAndThePaperHasToBeTheOne() async throws {
            answer((200, matched(reply("A Good Title of a Paper", ids: ["DOI": "10.1000/abc"]))))
            #expect(try await papers().paper(for: withTitle)?.address.absoluteString == "https://doi.org/10.1000/abc")
            #expect(addresses == ["https://api.semanticscholar.org/graph/v1/paper/search/match?query=A%20good%20title%20of%20a%20paper&\(fields)"])
            for wrong in [reply("A Good Title of a Book"), reply("A Good Title of a Paper", year: 2019)] {
                answer((200, matched(wrong)))
                #expect(try await papers().paper(for: withTitle) == nil)
            }
            answer((404, Data("{\"error\":\"Title match not found\"}".utf8)))
            #expect(try await papers().paper(for: withTitle) == nil)
        }

        @Test func nothingIsAskedWithoutANumberOrATitle() async throws {
            answer((500, Data()))
            #expect(try await papers().paper(for: Reference("S. Frixione and B. R. Webber, JHEP 0206 (2002) 029.")) == nil)
            #expect(addresses.isEmpty)
        }

        @Test func refusedItIsTriedTwiceMore() async throws {
            answer((429, Data()), (429, Data()), (200, matched(reply("A Good Title of a Paper"))))
            #expect(try await papers().paper(for: withTitle) != nil)
            #expect(pauses.withLock { $0 } == [.seconds(1), .seconds(3)])
            answer((429, Data()))
            await #expect(throws: LookupError.unavailable) { try await papers().paper(for: withTitle) }
            #expect(addresses.count == 3)
        }

        @Test func offlineIsUnavailable() async {
            StubURLProtocol.setHandler { _ in throw URLError(.notConnectedToInternet) }
            await #expect(throws: LookupError.unavailable) { try await papers().paper(for: withTitle) }
            await #expect(throws: LookupError.unavailable) {
                try await papers(StandInArxiv(answer: .failure(.paperUnavailable))).paper(for: withNumber)
            }
        }

        @Test func theSecondTimeAsksNothing() async throws {
            answer((200, matched(reply("A Good Title of a Paper"))))
            let papers = papers()
            let first = try await papers.paper(for: withTitle)
            #expect(try await papers.paper(for: withTitle) == first && addresses.count == 1)
            answer((404, Data()))
            let unknown = Reference("Ada One. Another title altogether. 2001.")
            #expect(try await papers.paper(for: unknown) == nil)
            #expect(try await papers.paper(for: unknown) == nil && addresses.count == 1)
            // But one that couldn't be looked up is, when it is wanted again.
            answer((500, Data()))
            let refused = Reference("Ada One. A third title for this. 2001.")
            _ = try? await papers.paper(for: refused)
            let before = addresses.count
            _ = try? await papers.paper(for: refused)
            #expect(addresses.count > before)
        }

        @Test func theRequestsNameNobody() async throws {
            answer((200, matched(reply("A Good Title of a Paper"))))
            _ = try await papers().paper(for: withTitle)
            let request = try #require(StubURLProtocol.requests.first)
            #expect(request.url?.absoluteString.contains("@") == false && request.httpBody == nil)
            #expect((request.allHTTPHeaderFields ?? [:]).keys.allSatisfy { ["Accept", "Accept-Encoding", "Accept-Language"].contains($0) })
        }
    }
}
