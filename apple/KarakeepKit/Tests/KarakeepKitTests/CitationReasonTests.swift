import Foundation
import Testing
@testable import KarakeepKit

private let request = CitationRequest(
    title: "Attention Is All You Need",
    before: "An older sentence. Another old one here. Recurrent networks are slow. Self-attention has been used in read-\ning tasks ",
    words: "[4]", after: ", and in others. A later one. The last one goes too far.",
    reference: "[4] Jianpeng Cheng. Long short-term memory-networks for machine reading. 2016.")

@Suite struct CitationReasonTests {
    @Test func theSentenceAndThoseBesideItAreSentWithTheCitationMarked() {
        let text = CitationPrompt(request).text
        #expect(text.contains("TITLE: Attention Is All You Need"))
        #expect(text.contains("Another old one here. Recurrent networks are slow. Self-attention has been used in reading tasks ⟦[4]⟧, and in others. A later one."))
        #expect(!text.contains("An older sentence") && !text.contains("too far"))
        #expect(text.contains("REFERENCE: [4] Jianpeng Cheng. Long short-term memory-networks for machine reading. 2016."))
    }

    @Test func aStopInACitationOrANameIsNoEnd() {
        let text = CitationPrompt(CitationRequest(title: nil, before: "First. Second. The work of Smith et al. (", words: "Lee et al., 2020",
                                                  after: ") was used. Next.", reference: "Lee.")).text
        #expect(text.contains("The work of Smith et al. (⟦Lee et al., 2020⟧) was used. Next."))
        #expect(!text.contains("TITLE"))
    }

    @Test func aSentenceWithoutAnEndIsCut() {
        let long = Array(repeating: "word", count: 2000).joined(separator: " ")
        let text = CitationPrompt(CitationRequest(title: nil, before: long + " ", words: "[1]", after: " " + long, reference: "One.")).text
        #expect(text.count < 3000 && text.contains("word ⟦[1]⟧ word"))
    }
}

extension ClientTests {
    @Suite struct CitationReasonRequestTests {
        private func answer(_ text: String, reason: String = "STOP") {
            let inner = String(decoding: try! JSONEncoder().encode(["use": text]), as: UTF8.self)
            let body = try! JSONSerialization.data(withJSONObject: ["candidates": [["content": ["parts": [["text": inner]]], "finishReason": reason]]])
            StubURLProtocol.setHandler { stubResponse($0.url!, body: body) }
        }
        private let model = GeminiExplainModel(key: { "k-1" }, session: .stubbed())

        @Test func oneSentenceIsAskedFor() async throws {
            answer(" It is an earlier use of self-attention for reading. ")
            #expect(try await model.reason(for: request) == "It is an earlier use of self-attention for reading.")
            let sent = try #require(StubURLProtocol.requests.first)
            #expect(sent.value(forHTTPHeaderField: "x-goog-api-key") == "k-1" && sent.url?.absoluteString.contains("k-1") == false)
            var data = Data()
            let stream = try #require(sent.httpBodyStream)
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
            let body = String(decoding: data, as: UTF8.self)
            #expect(body.contains("Jianpeng Cheng") && body.contains("\"use\"") && !body.contains("explanation"))
        }

        @Test func nothingIsSaidWhereTheSentencesDoNot() async throws {
            answer(" ")
            #expect(try await model.reason(for: request) == nil)
        }

        @Test func withoutAKeyNothingIsSent() async {
            answer("x")
            await #expect(throws: ExplainError.noKey) { try await GeminiExplainModel(key: { nil }, session: .stubbed()).reason(for: request) }
            #expect(StubURLProtocol.requests.isEmpty)
        }

        @Test func arefusalIsAFailure() async {
            answer("x", reason: "SAFETY")
            await #expect(throws: ExplainError.declined) { try await model.reason(for: request) }
        }
    }
}
