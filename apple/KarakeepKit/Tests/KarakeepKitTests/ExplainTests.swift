import Foundation
import Testing
@testable import KarakeepKit

private func request(_ selection: String = "Cats sleep a lot.", before: String = "", after: String = "", title: String? = nil,
                     abstract: String? = nil, picture: Data? = nil) -> ExplainRequest {
    ExplainRequest(selection: selection, before: before, after: after, title: title, abstract: abstract, picture: picture)
}

@Suite struct ExplainRequestTests {
    @Test func whatFitsIsLeftAlone() {
        let all = request("middle", before: "one two", after: "three four", title: "T", abstract: "A")
        #expect(all.trimmed(toCharacters: 1000) == all)
    }

    @Test func theFarthestContextGoesFirst() throws {
        let trimmed = try #require(request("middle", before: "far near", after: "close away", abstract: "abstract")
            .trimmed(toCharacters: 6 + 8 + 11))
        #expect(trimmed.selection == "middle")
        #expect(trimmed.before == "near")
        #expect(trimmed.after == "close")
        #expect(trimmed.abstract == "abstract")
    }

    @Test func aShortSideLeavesItsRoomToTheOther() throws {
        let trimmed = try #require(request("middle", before: "a", after: "one two three four five").trimmed(toCharacters: 6 + 1 + 13))
        #expect(trimmed.before == "a")
        #expect(trimmed.after == "one two three")
    }

    @Test func thenTheAbstractAndNeverTheSelection() throws {
        let trimmed = try #require(request("middle", before: "before", after: "after", title: "Title", abstract: "abstract")
            .trimmed(toCharacters: 12))
        #expect(trimmed == request("middle", title: "Title"))
        #expect(request("middle", title: "Title").trimmed(toCharacters: 6) == request("middle"))
        #expect(request("middle").trimmed(toCharacters: 5) == nil)
    }
}

@Suite struct ExplainPromptTests {
    @Test func onlyWholeSentencesOutsideThePassageCanBeTheSource() {
        let prompt = ExplainPrompt(request("Cats sleep for most of every single day.",
                                           before: "Most small mammals rest for many hours a day. Too short.",
                                           after: "Cats sleep for most of every single day. This saves them energy for the hunt."), style: .plain)
        #expect(prompt.source(1) == "Most small mammals rest for many hours a day.")
        #expect(prompt.source(2) == "This saves them energy for the hunt.")
        #expect(prompt.source(0) == nil && prompt.source(3) == nil && prompt.source(-1) == nil)
        #expect(prompt.text.contains("[1] Most small mammals"))
        #expect(!prompt.text.contains("] Too short."))
    }

    @Test func joinsBrokenLinesAndLeavesOutWhatIsMissing() {
        let prompt = ExplainPrompt(request("An atten-\ntion\nfunction"), style: .plain)
        #expect(prompt.text.contains("PASSAGE: An attention function"))
        for heading in ["TITLE", "ABSTRACT", "TEXT BEFORE", "TEXT AFTER"] { #expect(!prompt.text.contains(heading)) }
    }

    @Test func eachStyleAsksForSomethingElse() {
        let asks = [ExplainStyle.plain, .simpler, .example].map { ExplainPrompt(request(), style: $0).text }
        #expect(Set(asks).count == 3)
    }
}

/// The stub protocol is shared, so these run within the serialized client suite.
extension ClientTests {
    @Suite struct GeminiExplainTests {
        private static let secret = "test-key-123"
        private let model = GeminiExplainModel(key: { Self.secret }, session: .stubbed())

        private func reply(_ json: String, status: Int = 200) {
            StubURLProtocol.setHandler { stubResponse($0.url!, status: status, body: Data(json.utf8)) }
        }

        private func answer(_ explanation: String, source: Int, finish: String = "STOP") {
            let inner = String(decoding: try! JSONEncoder().encode(["explanation": explanation]), as: UTF8.self).dropLast()
                + ",\"source\":\(source)}"
            let text = String(decoding: try! JSONEncoder().encode(String(inner)), as: UTF8.self)
            reply(#"{"candidates":[{"content":{"parts":[{"text":\#(text)}]},"finishReason":"\#(finish)"}]}"#)
        }

        private func failure(_ request: ExplainRequest = request()) async -> ExplainError? {
            do throws(ExplainError) {
                _ = try await model.explain(request, style: .plain)
                return nil
            } catch { return error }
        }

        @Test func answersWithTheSentenceItRestsOn() async throws {
            answer(" They rest most of the day. ", source: 1)
            let answer = try await model.explain(request(before: "Most small mammals rest for many hours a day."), style: .plain)
            #expect(answer == Explanation(text: "They rest most of the day.", quote: "Most small mammals rest for many hours a day."))
        }

        @Test func withNoSourceThereIsNoQuote() async throws {
            answer("They rest.", source: 0)
            #expect(try await model.explain(request(), style: .plain) == Explanation(text: "They rest.", quote: nil))
        }

        @Test func theKeyIsInTheHeaderOnly() async throws {
            answer("They rest.", source: 0)
            _ = try await model.explain(request(), style: .plain)
            let sent = try #require(StubURLProtocol.requests.first)
            #expect(sent.url?.absoluteString
                == "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent")
            #expect(sent.value(forHTTPHeaderField: "x-goog-api-key") == Self.secret)
            #expect(try !String(decoding: body(of: sent), as: UTF8.self).contains(Self.secret))
        }

        @Test func sendsOnlyWhatIsInTheRequest() async throws {
            answer("They rest.", source: 0)
            let asked = request("The selection.", before: "The before.", after: "The after.", title: "The title", abstract: "The abstract.",
                                picture: Data([1, 2, 3]))
            _ = try await model.explain(asked, style: .plain)
            let sent = try #require(StubURLProtocol.requests.first)
            let json = try #require(try JSONSerialization.jsonObject(with: body(of: sent)) as? [String: Any])
            #expect(Set(json.keys) == ["systemInstruction", "contents", "generationConfig"])
            let contents = try #require(json["contents"] as? [[String: Any]])
            let parts = try #require(contents.first?["parts"] as? [[String: Any]])
            #expect(contents.count == 1 && parts.count == 2)
            #expect(parts[0]["text"] as? String == ExplainPrompt(asked, style: .plain).text)
            #expect((parts[1]["inlineData"] as? [String: String]) == ["mimeType": "image/png", "data": "AQID"])
        }

        @Test func withoutAKeyNothingIsSent() async {
            answer("They rest.", source: 0)
            for key in [nil, "", " \n"] {
                await #expect(throws: ExplainError.noKey) {
                    try await GeminiExplainModel(key: { key }, session: .stubbed()).explain(request(), style: .plain)
                }
            }
            #expect(StubURLProtocol.requests.isEmpty)
        }

        @Test func tooLongIsNotSent() async {
            answer("They rest.", source: 0)
            #expect(await failure(request(String(repeating: "word ", count: 5000))) == .tooLong)
            #expect(StubURLProtocol.requests.isEmpty)
        }

        @Test func eachFailureHasItsName() async {
            reply(#"{"error":{"code":400,"status":"INVALID_ARGUMENT","details":[{"reason":"API_KEY_INVALID"}]}}"#, status: 400)
            #expect(await failure() == .keyRefused)
            reply("{}", status: 403)
            #expect(await failure() == .keyRefused)
            reply(#"{"error":{"code":400,"status":"INVALID_ARGUMENT"}}"#, status: 400)
            #expect(await failure() == .failed)
            reply("{}", status: 429)
            #expect(await failure() == .limitReached)
            reply("{}", status: 503)
            #expect(await failure() == .failed)
            StubURLProtocol.setHandler { _ in throw URLError(.notConnectedToInternet) }
            #expect(await failure() == .offline)
            reply(#"{"promptFeedback":{"blockReason":"SAFETY"}}"#)
            #expect(await failure() == .declined)
            reply(#"{"candidates":[{"finishReason":"SAFETY"}]}"#)
            #expect(await failure() == .declined)
        }

        @Test func anEmptyOrBrokenAnswerIsAFailure() async {
            answer("  ", source: 0)
            #expect(await failure() == .failed)
            answer("Cut off", source: 0, finish: "MAX_TOKENS")
            #expect(await failure() == .failed)
            reply(#"{"candidates":[]}"#)
            #expect(await failure() == .failed)
            reply("not json")
            #expect(await failure() == .failed)
        }

        @Test func aKeyIsCheckedWithoutSendingAnyText() async throws {
            reply("{}")
            try await model.check()
            let sent = try #require(StubURLProtocol.requests.first)
            #expect(sent.httpMethod == "GET" && sent.httpBodyStream == nil)
            #expect(sent.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash")
            #expect(sent.value(forHTTPHeaderField: "x-goog-api-key") == Self.secret)
            reply("{}", status: 403)
            await #expect(throws: ExplainError.keyRefused) { try await model.check() }
        }
    }
}

private func body(of request: URLRequest) throws -> Data {
    let stream = try #require(request.httpBodyStream)
    stream.open()
    defer { stream.close() }
    var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
    while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
    return data
}

/// Asks the real Gemini about a sentence of a published paper, and only when it is given a key for that.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GEMINI_LIVE_KEY"] != nil)) struct LiveExplainTests {
    @Test(arguments: [ExplainStyle.plain, .simpler, .example]) func explainsARealSentence(style: ExplainStyle) async throws {
        let model = GeminiExplainModel(key: { ProcessInfo.processInfo.environment["GEMINI_LIVE_KEY"] })
        let answer = try await model.explain(ExplainRequest(
            selection: "The loss scales as a power-law with model size, dataset size, and the amount of compute used for training, "
                + "with some trends spanning more than seven orders of magnitude.",
            before: "We study empirical scaling laws for language model performance on the cross-entropy loss.",
            after: "Other architectural details such as network width or depth have minimal effects within a wide range. "
                + "These relationships allow us to determine the optimal allocation of a fixed compute budget.",
            title: "Scaling Laws for Neural Language Models"), style: style)
        print("LIVE \(style): \(answer)")
        #expect(answer.text.count < 700)
        if style == .example { #expect(answer.text.contains("Suppose")) }
    }
}
