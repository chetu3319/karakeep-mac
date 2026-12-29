import Foundation
import Testing
@testable import KarakeepKit

private func highlight(_ text: String?, start: Int = 0, end: Int = 0, prefix: String? = nil, suffix: String? = nil) -> Highlight {
    Highlight(id: "h", bookmarkId: "b", startOffset: start, endOffset: end, text: text, prefix: prefix, suffix: suffix)
}

private func span(_ page: Int, _ range: Range<Int>) -> PageSpan { PageSpan(page: page, range: range) }

/// The UTF-16 range of the `nth` occurrence of `part` on a page.
private func range(of part: String, in page: String, nth: Int = 0) -> Range<Int> {
    let text = page as NSString
    var found = NSRange(location: -1, length: 0)
    for _ in 0...nth {
        let from = found.location + 1
        found = text.range(of: part, options: .literal, range: NSRange(location: from, length: text.length - from))
    }
    return found.location..<(found.location + found.length)
}

/// What a placement says is on the pages.
private func words(_ spans: [PageSpan]?, _ pages: [String]) -> [String]? {
    spans?.map { (pages[$0.page] as NSString).substring(with: NSRange($0.range)) }
}

@Suite struct PDFTextTests {
    private let repeated = ["The cat sat on the mat. Then the dog sat on the mat. At last the fox sat on the mat."]

    @Test func describesASelection() throws {
        let pages = ["abc 0123456789 0123456789 0123456789 The quote. 9876543210 9876543210 9876543210 xyz"]
        let text = PDFText(pages: pages)
        let at = range(of: "The quote.", in: pages[0])
        let quote = try #require(text.quote([span(0, at)]))
        #expect(quote.text == "The quote.")
        #expect(quote.startOffset == at.lowerBound && quote.endOffset == at.upperBound)
        #expect(quote.prefix?.utf16.count == 32 && quote.suffix?.utf16.count == 32)
        #expect(quote.prefix?.hasSuffix("0123456789 ") == true)
        #expect(quote.suffix?.hasPrefix(" 9876543210") == true)
    }

    @Test func offsetsRunThroughAllPages() throws {
        let pages = ["First page ends here", "and the second begins"]
        let text = PDFText(pages: pages)
        let quote = try #require(text.quote([span(0, range(of: "ends here", in: pages[0])),
                                             span(1, range(of: "and the", in: pages[1]))]))
        #expect(quote.text == "ends here\nand the")
        #expect(quote.startOffset == 11 && quote.endOffset == 27)
        #expect(quote.prefix == "First page ")
        #expect(quote.suffix == " second begins")
        let placed = text.place(highlight(quote.text, start: quote.startOffset, end: quote.endOffset,
                                          prefix: quote.prefix, suffix: quote.suffix))
        #expect(words(placed, pages) == ["ends here", "and the"])
        // Another client joins pages with nothing between.
        #expect(words(text.place(highlight("ends hereand the")), pages) == ["ends here", "and the"])
    }

    @Test func selectionsAreTrimmedAndNeverSplitACharacter() throws {
        let pages = [String(repeating: "x", count: 40) + "  word \n" + "y😀" + String(repeating: "z", count: 40)]
        let text = PDFText(pages: pages)
        let quote = try #require(text.quote([span(0, 40..<48)]))
        #expect(quote.text == "word" && quote.startOffset == 42 && quote.endOffset == 46)
        // 32 units back or on would cut the face in half.
        let other = PDFText(pages: ["😀" + String(repeating: "a", count: 31) + "Q" + String(repeating: "b", count: 31) + "😀"])
        let cut = try #require(other.quote([span(0, 33..<34)]))
        #expect(cut.prefix == String(repeating: "a", count: 31))
        #expect(cut.suffix == String(repeating: "b", count: 31))
        #expect(text.quote([span(0, 40..<42)]) == nil)
        #expect(text.quote([]) == nil)
        #expect(text.quote([span(3, 0..<2)]) == nil)
        #expect(text.quote([span(0, 500..<510)]) == nil)
    }

    @Test func theStoredOffsetsWin() {
        let text = PDFText(pages: repeated)
        for nth in 0..<3 {
            let at = range(of: "sat on the mat", in: repeated[0], nth: nth)
            let placed = text.place(highlight("sat on the mat", start: at.lowerBound, end: at.upperBound))
            #expect(placed == [span(0, at)], "\(nth)")
        }
    }

    @Test func contextSettlesRepeats() {
        let text = PDFText(pages: repeated)
        let third = range(of: "sat on the mat", in: repeated[0], nth: 2)
        #expect(text.place(highlight("sat on the mat", prefix: "At last the fox ")) == [span(0, third)])
        let second = range(of: "sat on the mat", in: repeated[0], nth: 1)
        // The offsets point at the first, but what surrounds it disagrees.
        let first = range(of: "sat on the mat", in: repeated[0])
        #expect(text.place(highlight("sat on the mat", start: first.lowerBound, end: first.upperBound,
                                     prefix: "Then the dog ", suffix: ". At last")) == [span(0, second)])
    }

    @Test func driftedOffsetsTakeTheNearest() {
        let text = PDFText(pages: repeated)
        for nth in 0..<3 {
            let at = range(of: "sat on the mat", in: repeated[0], nth: nth)
            let placed = text.place(highlight("sat on the mat", start: at.lowerBound + 5, end: at.upperBound + 5))
            #expect(placed == [span(0, at)], "\(nth)")
        }
    }

    @Test(arguments: [-50, 0, 1_000_000, Int.max, Int.min]) func badOffsetsAreOnlyAHint(offset: Int) {
        let text = PDFText(pages: ["one two three"])
        #expect(text.place(highlight("two", start: offset, end: offset)) == [span(0, 4..<7)])
    }

    @Test(arguments: [
        // Hyphenated line breaks, one kept as a soft hyphen, and a real compound broken at its own hyphen.
        ("We pay atten-\ntion here", "pay attention", "pay atten-\ntion"),
        ("We pay atten\u{AD}tion here", "pay attention", "pay atten\u{AD}tion"),
        ("A well-\nknown fact", "well-known fact", "well-\nknown fact"),
        ("A well-known fact", "A well-\nknown", "A well-known"),
        // Ligatures: the range is in the page's own units.
        ("An ofﬁce full of ﬂuﬀ.", "office full of fluff", "ofﬁce full of ﬂuﬀ"),
        ("An office door", "ofﬁce", "office"),
        // Curly quotes, case, runs of space and lines.
        ("He said “don’t” twice", "said \"don't\"", "said “don’t”"),
        ("SHOUTED   across\n\nTHE room", "shouted across the room", "SHOUTED   across\n\nTHE room"),
        // Surrogates.
        ("x 😀 face then 𝔘nicode here", "😀 face then 𝔘nicode", "😀 face then 𝔘nicode"),
        ("É CAFÉ ouvert", "é café", "É CAFÉ"),
    ]) func comparedLoosely(page: String, quote: String, found: String) {
        #expect(words(PDFText(pages: [page]).place(highlight(quote)), [page]) == [found])
    }

    @Test func aWordHyphenatedAcrossPages() {
        let pages = ["to pay atten-", "tion to it"]
        #expect(words(PDFText(pages: pages).place(highlight("pay attention to")), pages) == ["pay atten-", "tion to"])
    }

    @Test func notPlacedIsNeverAGuess() {
        let text = PDFText(pages: ["The cat sat on the mat"])
        #expect(text.place(highlight("the dog sat")) == nil)
        #expect(text.place(highlight(nil, start: 0, end: 5)) == nil)
        #expect(text.place(highlight("", start: 0, end: 5)) == nil)
        #expect(text.place(highlight("  \n ", start: 0, end: 5)) == nil)
        #expect(PDFText(pages: []).place(highlight("x")) == nil)
        #expect(PDFText(pages: ["", " \n"]).isEmpty)
        #expect(!text.isEmpty)
    }

    // MARK: For an explanation

    @Test func findsAQuoteHoweverItIsWritten() {
        let pages = ["Models use an atten-\ntion function that “ﬁnds” the best match.", "Another page of words."]
        let text = PDFText(pages: pages)
        #expect(words(text.find("an attention function that \"finds\" the best"), pages)
            == ["an atten-\ntion function that “ﬁnds” the best"])
        #expect(words(text.find("best match. Another page of"), pages) == ["best match.", "Another page of"])
    }

    @Test func findsNothingTooShortOrNotThere() {
        let text = PDFText(pages: ["The cat sat on the mat"])
        #expect(text.find("the cat sat") == nil)
        #expect(text.find("the cat sat on") != nil)
        #expect(text.find("the dog sat on the mat") == nil)
        #expect(text.find("") == nil)
    }

    @Test func surroundingsStopAtTheEndsOfTheDocument() {
        let pages = ["One two three", "four five six"]
        let text = PDFText(pages: pages)
        let five = [span(1, range(of: "five", in: pages[1]))]
        #expect(text.surroundings(of: five, characters: 1000) == ("One two three\nfour ", " six"))
        #expect(text.surroundings(of: five, characters: 9) == ("hree\nfour ", " six"))
        #expect(text.surroundings(of: [span(0, 0..<3), span(1, 0..<4)], characters: 5) == ("", " five"))
        #expect(text.surroundings(of: [], characters: 5) == ("", ""))
        #expect(PDFText(pages: ["😀ab"]).surroundings(of: [span(0, 3..<4)], characters: 2) == ("a", ""))
    }

    @Test func theAbstractIsOnTheFirstPage() {
        #expect(PDFText(pages: ["Title\nABSTRACT\nWe show it."]).abstract == "We show it.")
        #expect(PDFText(pages: ["Title\nWe show it."]).abstract == "Title\nWe show it.")
        #expect(PDFText(pages: ["Abstract " + String(repeating: "word ", count: 1000)]).abstract?.count == 1499)
        #expect(PDFText(pages: [" ", "Abstract"]).abstract == nil)
        #expect(PDFText(pages: []).abstract == nil)
    }

    /// Normalising once per document is what makes this quick.
    @Test func aLongBookIsQuick() {
        let line = "Sentence number %d of the long book goes on about paper, ink and the binding of it.\n"
        let pages = (0..<1000).map { page in (0..<35).map { String(format: line, page * 35 + $0) }.joined() }
        let highlights = (0..<200).map { highlight("number \($0 * 170) of the long book", start: 7, end: 9) }
        let started = ContinuousClock.now
        let text = PDFText(pages: pages)
        let placed = highlights.map { text.place($0) }
        let taken = ContinuousClock.now - started
        #expect(placed.allSatisfy { $0 != nil })
        #expect(taken < .seconds(10), "\(taken)")
        print("PDFText long book: \(taken)")
    }
}
