import CoreGraphics
import Foundation
import Testing
@testable import KarakeepKit

/// A page's lines from its top down, 11 points apart: "> " indents a line, an empty one leaves a gap, and "# " makes it larger.
private func lines(_ page: Int, x: Double = 100, top: Double = 700, width: Double = 200, _ texts: [String]) -> [TextLine] {
    texts.enumerated().compactMap { number, text in
        guard !text.isEmpty else { return nil }
        let isHeading = text.hasPrefix("# "), isIndented = text.hasPrefix("> ")
        let height = isHeading ? 12.0 : 9
        let words = isHeading || isIndented ? String(text.dropFirst(2)) : text
        return TextLine(page: page, box: CGRect(x: x + (isIndented ? 12 : 0), y: top - Double(number) * 11 - height,
                                                width: width, height: height), text: words)
    }
}

/// Where LaTeX puts it: a little over the line, and to its left.
private func start(_ page: Int, line: Int, x: Double = 95, top: Double = 700) -> Destination {
    Destination(page: page, x: x, y: top - Double(line) * 11 + 4)
}

@Suite struct ReferenceListTests {
    @Test func runsToTheNextReference() {
        let list = ReferenceList(lines: lines(0, ["# References", "[1] Ada One. First paper.", "> Journal, 2001.", "[2] Bo Two. Second, 2002."]),
                                 starts: [start(0, line: 3), start(0, line: 1)])
        #expect(list.reference(at: start(0, line: 1)) == "[1] Ada One. First paper. Journal, 2001.")
        #expect(list.reference(at: start(0, line: 3)) == "[2] Bo Two. Second, 2002.")
    }

    @Test func aWordBrokenOverALineIsWhole() {
        let list = ReferenceList(lines: lines(0, ["Ada One. Effi-", "> cient models, volume 3-", "> 4. 2001."]), starts: [start(0, line: 0)])
        #expect(list.reference(at: start(0, line: 0)) == "Ada One. Efficient models, volume 3-4. 2001.")
    }

    @Test func goesOnInTheNextColumn() {
        let all = lines(0, x: 50, ["Ada One. First paper,", "> 2001.", "Bo Two. Second paper, in"])
            + lines(0, x: 310, ["> a long journal, 2002.", "Cy Three. Third, 2003."])
        let second = start(0, line: 2, x: 45), third = start(0, line: 1, x: 305)
        let list = ReferenceList(lines: all, starts: [start(0, line: 0, x: 45), second, third])
        #expect(list.reference(at: second) == "Bo Two. Second paper, in a long journal, 2002.")
        #expect(list.reference(at: third) == "Cy Three. Third, 2003.")
    }

    @Test func aStartAtTheFootOfAColumnIsOfTheNext() {
        // LaTeX leaves the anchor behind when the reference itself no longer fits.
        let all = lines(0, x: 50, ["Ada One. First paper,", "> 2001."]) + lines(0, x: 310, ["Bo Two. Second, 2002."])
        let foot = start(0, line: 2, x: 45)
        let list = ReferenceList(lines: all, starts: [start(0, line: 0, x: 45), foot])
        #expect(list.reference(at: foot) == "Bo Two. Second, 2002.")
        #expect(list.reference(at: start(0, line: 0, x: 45)) == "Ada One. First paper, 2001.")
    }

    @Test func goesOnOverThePageWithoutItsFurniture() {
        let all = lines(0, ["A Journal of Tests 11", "Text of the paper.", "11"])
            + lines(1, ["A Journal of Tests 12", "Ada One. First paper, in a", "12"])
            + lines(2, ["A Journal of Tests 13", "> long journal, 2001.", "Bo Two. Second, 2002.", "13"])
        let list = ReferenceList(lines: all, starts: [start(1, line: 1), start(2, line: 2)])
        #expect(list.reference(at: start(1, line: 1)) == "Ada One. First paper, in a long journal, 2001.")
        #expect(list.reference(at: start(2, line: 2)) == "Bo Two. Second, 2002.")
    }

    @Test func anUncitedOneBetweenIsLeftOutByItsNumber() {
        // Nothing leads to [2].
        let all = lines(0, ["[1] Ada One. First, 2001.", "[2] Bo Two. Second, 2002.", "[3] Cy Three. See [2] of", "> [4] there, 2003."])
        let list = ReferenceList(lines: all, starts: [start(0, line: 0), start(0, line: 2)])
        #expect(list.reference(at: start(0, line: 0)) == "[1] Ada One. First, 2001.")
        #expect(list.reference(at: start(0, line: 2)) == "[3] Cy Three. See [2] of [4] there, 2003.")
        let dotted = lines(0, ["1. Ada One. First, vol.", "> 2. 2001.", "2. Bo Two. Second, 2002."])
        #expect(ReferenceList(lines: dotted, starts: [start(0, line: 0)]).reference(at: start(0, line: 0))
            == "1. Ada One. First, vol. 2. 2001.")
    }

    @Test func anUncitedOneBetweenIsLeftOutByItsIndent() {
        let all = lines(0, ["Ada One. First paper,", "> 2001.", "Bo Two. Second paper,", "> 2002.", "Cy Three. Third, 2003."])
        let list = ReferenceList(lines: all, starts: [start(0, line: 0), start(0, line: 4)])
        #expect(list.reference(at: start(0, line: 0)) == "Ada One. First paper, 2001.")
    }

    @Test func theLastEndsAtAHeadingOrAGap() {
        let heading = lines(0, ["Ada One. First,", "> 2001.", "# A Proofs", "Here we prove."])
        #expect(ReferenceList(lines: heading, starts: [start(0, line: 0)]).reference(at: start(0, line: 0)) == "Ada One. First, 2001.")
        let gap = lines(0, ["Ada One. First,", "> 2001.", "", "", "", "Figure 3: Something."])
        #expect(ReferenceList(lines: gap, starts: [start(0, line: 0)]).reference(at: start(0, line: 0)) == "Ada One. First, 2001.")
        let page = lines(0, ["Ada One. First,", "> 2001."]) + lines(1, ["Table 9 has the rest"])
        #expect(ReferenceList(lines: page, starts: [start(0, line: 0)]).reference(at: start(0, line: 0)) == "Ada One. First, 2001.")
    }

    @Test func theLastEndsAfterAThousandCharacters() throws {
        let all = lines(0, ["Ada One. First"] + Array(repeating: "more words and still more words", count: 60))
        let found = try #require(ReferenceList(lines: all, starts: [start(0, line: 0)]).reference(at: start(0, line: 0)))
        #expect(found.count <= 1000 && found.count > 900)
        #expect(["more", "words", "and", "still"].contains { found.hasSuffix(" " + $0) })
    }

    @Test func nothingWhereThereAreNoWords() {
        let list = ReferenceList(lines: lines(0, ["Ada One. First, 2001."]), starts: [])
        #expect(list.reference(at: Destination(page: 0, x: 95, y: 100)) == nil)
        #expect(list.reference(at: Destination(page: 4, x: 95, y: 700)) == nil)
    }

    @Test func knowsWhatLeadsIntoTheList() {
        let all = lines(0, ["# References", "is a word that is used here too", "Text."])
            + lines(1, ["Text.", "# 7. REFERENCES", "[1] Ada One. First, 2001.", "[2] Bo Two. Second, 2002.", "# A Proofs", "Here we prove."])
        let list = ReferenceList(lines: all, starts: [])
        #expect(list.leadsIntoList(start(1, line: 2)) && list.leadsIntoList(start(1, line: 3)))
        #expect(!list.leadsIntoList(start(0, line: 1)) && !list.leadsIntoList(start(1, line: 0)))
        #expect(!list.leadsIntoList(start(1, line: 1)) && !list.leadsIntoList(start(1, line: 5)))
        #expect(!ReferenceList(lines: lines(0, ["Text."]), starts: []).leadsIntoList(start(0, line: 0)))
    }
}

@Suite struct ReferenceColumnTests {
    // Some files say only how high a place is, which is in both columns.
    private let list: ReferenceList
    private let top = Destination(page: 0, x: nil, y: 704)

    init() {
        let all = lines(0, x: 50, ["Ada One and Al Uno. First,", "> 2001.", "Bo Two. Second, 2002."])
            + lines(0, x: 310, ["Cy Three. Third paper, in a", "> journal, 2003.", "Di Four. Fourth, 2004a."])
        list = ReferenceList(lines: all, starts: [top, Destination(page: 0, x: nil, y: 682)])
    }

    @Test func theLinksOwnWordsTellTheColumn() {
        #expect(list.reference(at: top, for: "One & Uno 2001") == "Ada One and Al Uno. First, 2001.")
        #expect(list.reference(at: top, for: "Three, 2003") == "Cy Three. Third paper, in a journal, 2003.")
        #expect(list.reference(at: Destination(page: 0, x: nil, y: 682), for: "2004a") == "Di Four. Fourth, 2004a.")
    }

    @Test func aFirstAuthorCountsForMoreAndABrokenNameIsWhole() {
        // The other column has the name and the year too, but not first; and the name is broken over a line of the text.
        let all = lines(0, x: 50, ["Sandler, M. First, 2018."]) + lines(0, x: 310, ["Lee, K. and Sandler, M. Second, 2018."])
        let list = ReferenceList(lines: all, starts: [top])
        #expect(list.reference(at: top, for: "San- dler et al. 2018") == "Sandler, M. First, 2018.")
        #expect(list.reference(at: top, for: "Lee & Sandler 2018") == "Lee, K. and Sandler, M. Second, 2018.")
    }

    @Test func noneIsBetterThanTheWrongOne() {
        #expect(list.reference(at: top, for: "Someone, 1999") == nil)
        #expect(list.reference(at: top) == nil)
    }
}

/// What real papers do.
@Suite struct ReferenceOddityTests {
    @Test func aNumberIsFoundThoughTheLinkLeadsBesideIt() {
        // Some leave every anchor a line too high or too low.
        let all = lines(0, ["References", "[1] Ada One. First,", "> 2001.", "[2] Bo Two. Second, 2002.", "[3] Cy Three. Third, 2003."])
        let list = ReferenceList(lines: all, starts: [start(0, line: 1), start(0, line: 2), start(0, line: 4)])
        #expect(list.reference(at: start(0, line: 2), for: "2") == "[2] Bo Two. Second, 2002.")
        #expect(list.reference(at: start(0, line: 4), for: "[2") == "[2] Bo Two. Second, 2002.")
        #expect(list.reference(at: start(0, line: 1), for: "1") == "[1] Ada One. First, 2001.")
    }

    @Test func linesAreReadFromTheTopDown() {
        // PDFKit tells the numbers first, or a short last line before the ones over it.
        let one = lines(0, x: 100, ["[1]", "", "[2]"]), other = lines(0, x: 120, ["Ada One. First,", "2001.", "Bo Two. Second, 2002."])
        let numbers = ReferenceList(lines: one + other, starts: [start(0, line: 0), start(0, line: 2)])
        #expect(numbers.reference(at: start(0, line: 0), for: "1") == "[1] Ada One. First, 2001.")
        let whole = lines(0, ["Ada One. First,", "> second line of it,", "> 2001.", "Bo Two."])
        let list = ReferenceList(lines: [whole[0], whole[2], whole[1], whole[3]], starts: [start(0, line: 0), start(0, line: 3)])
        #expect(list.reference(at: start(0, line: 0)) == "Ada One. First, second line of it, 2001.")
    }

    @Test func aFirstLineTallerThanItsPlaceIsStillTheFirst() {
        let all = lines(0, ["Ada One. First,", "> 2001.", "Bo Two. Second,", "> 2002."])
        // Two points under the line's top, as an accent makes it.
        let low = Destination(page: 0, x: 95, y: 698), second = Destination(page: 0, x: 95, y: 700 - 22 - 2)
        let list = ReferenceList(lines: all, starts: [low, second])
        #expect(list.reference(at: low) == "Ada One. First, 2001.")
        #expect(list.reference(at: second) == "Bo Two. Second, 2002.")
        // As close to the line before, which is the end of another.
        let end = Destination(page: 0, x: 95, y: 700 - 11 - 2)
        #expect(ReferenceList(lines: all, starts: [end]).reference(at: end) == "Bo Two. Second, 2002.")
    }
}

@Suite struct ReferencePieceTests {
    @Test func aLineInTwoPiecesIsOne() {
        // As PDFKit has it around an accent.
        let all = [TextLine(page: 0, box: CGRect(x: 100, y: 691, width: 180, height: 9), text: "Ada One and Bo Kocisk"),
                   TextLine(page: 0, box: CGRect(x: 280.5, y: 691, width: 8, height: 9), text: "y,"),
                   TextLine(page: 0, box: CGRect(x: 112, y: 680, width: 180, height: 9), text: "T. First, 2001.")]
        #expect(ReferenceList(lines: all, starts: [start(0, line: 0)]).reference(at: start(0, line: 0)) == "Ada One and Bo Kocisky, T. First, 2001.")
    }

    @Test func aNumberSetApartIsTheBeginning() {
        let numbers = lines(0, x: 100, ["[1]", "", "[2]", "", "[3]", "", "[4]", ""])
        let words = lines(0, x: 120, ["Ada One. First,", "2001.", "Bo Two. Second,", "2002.", "Cy Three. Third,", "2003.", "Di Four. Fourth,", "2004."])
        // Level with both the number and the words, and nearer the words.
        let starts = [0, 2, 4, 6].map { start(0, line: $0, x: 115) }
        let list = ReferenceList(lines: numbers + words, starts: starts)
        #expect(list.reference(at: starts[1]) == "[2] Bo Two. Second, 2002.")
        #expect(list.reference(at: starts[3]) == "[4] Di Four. Fourth, 2004.")
    }

    @Test func aReferencePrintedTwiceIsNotAPagesHead() {
        // The bibliography of a paper and that of its appendix.
        let once = ["# References", "Ada One. First, 2001.", "Bo Two. Second, 2002.", "Cy Three. Third, 2003.", "Di Four. Fourth, 2004."]
        let all = lines(3, once) + lines(9, once)
        #expect(ReferenceList(lines: all, starts: [start(3, line: 1), start(3, line: 2)]).reference(at: start(3, line: 1)) == "Ada One. First, 2001.")
    }
}
