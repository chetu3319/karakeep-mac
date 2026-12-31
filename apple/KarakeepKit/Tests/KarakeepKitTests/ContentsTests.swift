import Foundation
import Testing
@testable import KarakeepKit

private func paper(_ texts: [(title: String, text: String)], title: String? = "On paper") -> PaperText {
    PaperText(title: title, parts: texts.enumerated().map { .init(id: $0, level: 0, title: $1.title, text: $1.text) })
}

private func long(_ word: String, _ count: Int) -> String { String(repeating: "\(word) goes on. ", count: count) }

@Suite struct PaperTextTests {
    /// Sections of a text of one page, each starting at its title.
    private func paper(_ text: String, _ titles: [(level: Int, title: String)]) -> PaperText {
        let headings = titles.map { level, title in
            let range = NSRange(text.range(of: title)!, in: text)
            return Heading(level: level, title: title, place: Destination(page: 0, x: 0, y: 0), words: [PageSpan(page: 0, range: range.location..<range.upperBound)])
        }
        let whole = PDFText(pages: [text])
        return PaperText(title: "On paper", sections: PaperSection.sections(headings, in: whole), of: whole)
    }

    @Test func eachHasItsOwnWords() {
        let paper = paper("1 Methods\nWhat they share is said here, before either.\n1.1 Wet\nWater was poured over the sheets.\n1.2 Dry\nThe sheets were hung to dry.",
                          [(0, "1 Methods"), (1, "1.1 Wet"), (1, "1.2 Dry")])
        #expect(paper.parts.map(\.id) == [0, 1, 2] && paper.parts.map(\.level) == [0, 1, 1])
        #expect(paper.parts[0].text.contains("before either") && !paper.parts[0].text.contains("Water"))
        #expect(paper.parts[1].text == "Water was poured over the sheets.")
    }

    @Test func referencesAndTheLikeAreLeftOut() {
        let paper = paper("1 Results\nThe sheet grew by a tenth when wet.\n5 Acknowledgements\nWe thank Ada for the water.\nReferences\n[1] Ada Quill. Paper.",
                          [(0, "1 Results"), (0, "5 Acknowledgements"), (0, "References")])
        #expect(paper.parts.map(\.title) == ["1 Results"])
    }

    /// Where the list of sections doesn't say where the references are.
    @Test func referencesWithinTheLastSectionAreCutOff() {
        let paper = paper("1 Results\nThe sheet grew by a tenth.\n2 Conclusion\nPaper grows when it is wet.\nAcknowledgments\nWe thank Ada.\nReferences\n[1] Ada Quill. Paper.",
                          [(0, "1 Results"), (0, "2 Conclusion")])
        #expect(paper.parts[1].text == "Paper grows when it is wet.")
    }

    @Test func aSectionWithoutWordsIsNotAskedFor() {
        let paper = paper("1 Results\nThe sheet grew by a tenth.\n2 Tables\n3 Conclusion\nPaper grows when it is wet.", [(0, "1 Results"), (0, "2 Tables"), (0, "3 Conclusion")])
        #expect(paper.parts.map(\.id) == [0, 2])
    }
}

@Suite struct ContentsPromptTests {
    @Test func hasTheTitleAndEachSection() {
        let text = ContentsPrompt(paper([("1 Introduction", "Paper is flat."), ("2 Results", "It grew.")]), limit: 1000).text
        for words in ["On paper", "1 Introduction", "Paper is flat.", "2 Results", "It grew."] { #expect(text.contains(words)) }
    }

    /// Each in proportion, with its beginning and its end.
    @Test func aLongPaperIsCutToTheLimit() {
        let text = ContentsPrompt(paper([("1 One", "First words. " + long("one", 2000) + "Last words of one."), ("2 Two", long("two", 1000) + "Last words of two."), ("3 Three", "Short.")]), limit: 9000).text
        #expect(text.count <= 9000 && text.count > 8000)
        for words in ["First words.", "Last words of one.", "Last words of two.", "Short."] { #expect(text.contains(words)) }
        let (one, two) = (text.count(where: { $0 == "o" }), text.components(separatedBy: "two goes").count)
        #expect(one > two * 2)
    }

    @Test func aPaperWithinTheLimitIsWhole() {
        let words = long("one", 100)
        #expect(ContentsPrompt(paper([("1 One", words)]), limit: 200_000).text.contains(words.trimmingCharacters(in: .whitespaces)))
    }
}

@Suite struct SectionLinesTests {
    private let results = "A sheet of 1,000 fibres grew by 28.8 % over 12.5 hours, from 0.1 mm to 1 234 mm, and GPT-3 agreed."

    private func kept(_ line: String) -> Bool { SectionLines.checked([0: line], for: paper([("4 Results", results)]))[0] != nil }

    @Test func numbersMustBeInTheSection() {
        #expect(kept("Sheets grow when wet."))
        #expect(kept("A sheet grew by 28.8% in 12.5 hours."))
        #expect(!kept("A sheet grew by 29% in 12.5 hours."))
        #expect(!kept("A sheet grew by 8.8%."))
        #expect(!kept("A sheet grew by 28%."))
    }

    @Test(arguments: ["1000 fibres grew.", "1,000 fibres grew.", "Grew to 1,234 mm.", "GPT-3 agreed.", "It grew by 28.8 %."])
    func theSameNumberWrittenOtherwise(_ line: String) { #expect(kept(line)) }

    /// A part's numbers are its section's too.
    @Test func aSectionHasItsPartsNumbers() {
        let paper = PaperText(title: nil, parts: [.init(id: 3, level: 0, title: "3 Results", text: "Shown below."),
                                                  .init(id: 4, level: 1, title: "3.1 Wet", text: "It grew by 12 %."),
                                                  .init(id: 5, level: 0, title: "4 Discussion", text: "It grew by 40 %.")])
        let lines = SectionLines.checked([3: "Sheets grew by 12%.", 4: "It grew by 12%.", 5: "It grew by 12%."], for: paper)
        #expect(lines.keys.sorted() == [3, 4])
    }

    @Test func aSectionNotAskedForIsLeftOut() {
        #expect(SectionLines.checked([0: " It grew. ", 7: "It shrank.", 1: " "], for: paper([("4 Results", results), ("5 End", "End.")])) == [0: "It grew."])
    }
}

/// The stub protocol is shared, so these run within the serialized client suite.
extension ClientTests {
    @Suite struct GeminiContentsTests {
        private static let secret = "test-key-123"
        private let model = GeminiExplainModel(key: { Self.secret }, session: .stubbed())
        private let asked = paper([("1 Introduction", "Paper is flat."), ("2 Results", "It grew by 12 %.")])

        private func reply(_ json: String, status: Int = 200) {
            StubURLProtocol.setHandler { stubResponse($0.url!, status: status, body: Data(json.utf8)) }
        }

        private func answer(_ inner: String, finish: String = "STOP") {
            let text = String(decoding: try! JSONEncoder().encode(inner), as: UTF8.self)
            reply(#"{"candidates":[{"content":{"parts":[{"text":\#(text)}]},"finishReason":"\#(finish)"}]}"#)
        }

        private func failure() async -> ExplainError? {
            do throws(ExplainError) {
                _ = try await model.lines(for: asked)
                return nil
            } catch { return error }
        }

        @Test func linesComeByTheirNumbers() async throws {
            answer(#"{"lines":[{"section":1,"line":"Says paper is flat."},{"section":2,"line":"Sheets grew by 12%."},{"section":9,"line":"What?"}]}"#)
            #expect(try await model.lines(for: asked) == [0: "Says paper is flat.", 1: "Sheets grew by 12%."])
        }

        @Test func theKeyIsOnlyInTheHeader() async throws {
            answer(#"{"lines":[]}"#)
            _ = try await model.lines(for: asked)
            let request = try #require(StubURLProtocol.requests.first)
            #expect(StubURLProtocol.requests.count == 1 && request.value(forHTTPHeaderField: "x-goog-api-key") == Self.secret)
            #expect(request.url?.absoluteString.contains(Self.secret) == false)
            let body = try #require(request.httpBodyStream.map { stream -> Data in
                stream.open()
                defer { stream.close() }
                var data = Data(), buffer = [UInt8](repeating: 0, count: 65_536)
                while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
                return data
            })
            let text = String(decoding: body, as: UTF8.self)
            #expect(!text.contains(Self.secret) && text.contains("Paper is flat."))
            let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            let schema = try #require((json["generationConfig"] as? [String: Any])?["responseJsonSchema"] as? [String: Any])
            let lines = try #require((schema["properties"] as? [String: Any])?["lines"] as? [String: Any])
            #expect(lines["type"] as? String == "array" && (lines["items"] as? [String: Any])?["required"] as? [String] == ["line", "section"])
        }

        @Test func eachFailureHasItsName() async {
            reply("{}", status: 403)
            #expect(await failure() == .keyRefused)
            reply("{}", status: 429)
            #expect(await failure() == .limitReached)
            reply("{}", status: 500)
            #expect(await failure() == .failed)
            answer(#"{"lines":["#, finish: "MAX_TOKENS")
            #expect(await failure() == .failed)
            reply(#"{"promptFeedback":{"blockReason":"SAFETY"}}"#)
            #expect(await failure() == .declined)
            StubURLProtocol.setHandler { _ in throw URLError(.notConnectedToInternet) }
            #expect(await failure() == .offline)
        }

        @Test func nothingIsAskedWithoutAKeyOrWords() async throws {
            answer(#"{"lines":[]}"#)
            await #expect(throws: ExplainError.noKey) { try await GeminiExplainModel(key: { nil }, session: .stubbed()).lines(for: asked) }
            #expect(try await model.lines(for: PaperText(title: "On paper", parts: [])) == [:])
            #expect(StubURLProtocol.requests.isEmpty)
        }
    }
}
