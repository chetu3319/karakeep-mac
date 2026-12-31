import Foundation
import Testing
@testable import KarakeepKit

@Suite struct SharedLinesFileTests {
    private let file = SharedLinesFile(pdf: "ab12", titles: ["1 Wet", "2 Dry"], lines: [0: "Sheets grow.", 1: "They shrink."])

    private func page(_ file: SharedLinesFile) throws -> String { String(decoding: try #require(file.data()), as: UTF8.self) }
    private func read(_ page: String) -> SharedLinesFile? { SharedLinesFile(Data(page.utf8)) }

    @Test func itComesBackAsItWas() throws { #expect(read(try page(file)) == file) }

    @Test(arguments: ["</script><script>alert(1)</script>", "<!--<script>", "R&D &lt; “quotes” \"and\" 'these'", "Über 水 🙂 \u{2028} \\u003c \\", "a/b"])
    func anyWordsComeBack(_ words: String) throws {
        let odd = SharedLinesFile(pdf: "ab12", titles: [words, "2 Dry"], lines: [0: words])
        let page = try page(odd)
        #expect(read(page) == odd)
        // Nothing of theirs is a tag.
        #expect(page.components(separatedBy: "<script").count == 2 && page.components(separatedBy: "</script").count == 2 && !page.contains("<!--"))
    }

    @Test func aPersonCanReadIt() throws {
        let page = try page(SharedLinesFile(pdf: "ab12", titles: ["R&D", "2 <Dry>"], lines: [0: "Sheets grow."]))
        #expect(page.hasPrefix("<!doctype html>") && page.contains("charset=\"utf-8\""))
        #expect(page.contains("R&amp;D") && page.contains("2 &lt;Dry&gt;") && page.contains("Sheets grow.</"))
    }

    @Test func nothingLargerThanAMegabyteIsWrittenOrRead() throws {
        let titles = (0..<2000).map { "\($0) " + String(repeating: "x", count: 600) }
        #expect(SharedLinesFile(pdf: "ab12", titles: titles, lines: [0: "Sheets grow."]).data() == nil)
        let small = try page(file)
        #expect(read(small + String(repeating: " ", count: SharedLinesFile.limit - small.utf8.count)) != nil)
        #expect(read(small + String(repeating: " ", count: SharedLinesFile.limit)) == nil)
    }

    @Test func anotherFormatCountsAsNone() throws {
        let page = try page(file)
        #expect(page.contains("\"format\":1"))
        #expect(read(page.replacing("\"format\":1", with: "\"format\":2")) == nil)
    }

    @Test func aDamagedOneCountsAsNone() throws {
        let page = try page(file)
        for broken in ["", "<!doctype html><p>Sign in</p>", String(page.prefix(page.count / 2)), page.replacing("\"titles\"", with: "\"names\""),
                       page.replacing("</script>", with: "")] { #expect(read(broken) == nil) }
        #expect(SharedLinesFile(Data([0xFF, 0xFE]) + Data(page.utf8)) == nil)
    }

    /// Such are never written, and would not be read again.
    @Test(arguments: [[:], [2: "For no section."], [-1: "Nor this."], [0: " "], [0: String(repeating: "long ", count: 400)]] as [[Int: String]])
    func linesThatCannotBeShownCountAsNone(_ lines: [Int: String]) throws {
        #expect(SharedLinesFile(pdf: "ab12", titles: ["1 Wet", "2 Dry"], lines: lines).data() == nil)
        let json = String(decoding: try JSONEncoder().encode(lines), as: UTF8.self)
        #expect(read("<script type=\"application/json\">{\"format\":1,\"pdf\":\"ab12\",\"titles\":[\"1 Wet\",\"2 Dry\"],\"lines\":\(json)}</script>") == nil)
    }
}
