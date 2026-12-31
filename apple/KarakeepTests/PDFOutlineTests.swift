import AppKit
import KarakeepKit
import PDFKit
import Testing
@testable import Karakeep

/// A paper made line by line, whose sections are to be found.
@MainActor private struct Paper {
    var pdf = LinkedPDF(lines: [])
    private var page = 0, column = 0
    var y = 740.0
    let columns: Int

    init(columns: Int = 1) { self.columns = columns }

    private var x: Double { 60 + Double(column) * 250 }

    mutating func turn() {
        column += 1
        if column == columns { (column, page) = (0, page + 1) }
        y = 740
    }

    mutating func line(_ text: String, size: Double = 10, indent: Double = 0) {
        if y < 60 { turn() }
        pdf.lines.append(.init(page: page, x: x + indent, y: y, text: text, size: size))
        y -= size * 1.2
    }

    mutating func heading(_ text: String, size: Double = 12) {
        if y < 100 { turn() }
        y -= 8
        line(text, size: size)
        y -= 4
    }

    mutating func words(_ count: Int = 12, about: String = "paper") {
        for index in 0..<count {
            line(columns == 1 ? "The \(about) lies flat on the table and is measured once more in line \(index), as it was before it was wet, by all."
                 : "The \(about) lies flat on the table in line \(index) as before.")
        }
    }

    func document() throws -> PDFDocument { try pdf.document() }

    func sections(_ change: (PDFDocument) -> Void = { _ in }) throws -> (list: [PaperSection], text: PDFText) {
        let document = try document()
        change(document)
        let text = PDFText(pages: (0..<document.pageCount).map { document.page(at: $0)?.string ?? "" })
        return (PDFOutlineReader.sections(of: document, text: text), text)
    }
}

/// Gives a document an outline: titles with their depth, and the page and height they lead to, if any.
private func outline(_ entries: [(depth: Int, title: String, page: Int?, y: Double)], in document: PDFDocument) {
    let root = PDFOutline()
    var path = [root]
    for entry in entries {
        let item = PDFOutline()
        item.label = entry.title
        if let page = entry.page.flatMap(document.page(at:)) { item.destination = PDFDestination(page: page, at: CGPoint(x: 60, y: entry.y)) }
        path = Array(path.prefix(entry.depth + 1))
        path[entry.depth].insertChild(item, at: path[entry.depth].numberOfChildren)
        path.append(item)
    }
    document.outlineRoot = root
}

@MainActor @Suite struct PDFOutlineTests {
    private func plain(pages: Int = 3) -> Paper {
        var paper = Paper()
        for number in 0..<pages {
            for part in ["First", "Second"] {
                paper.heading("\(part) thing of \(number)")
                paper.words(10, about: "\(part)\(number)")
            }
            paper.turn()
        }
        return paper
    }

    @Test func anOutlineGivesSectionsAndOneLevelUnderThem() throws {
        let (list, text) = try plain().sections {
            outline([(0, "First thing of 0", 0, 745), (0, "First thing of 1", 1, 745), (1, "Second thing of 1", 1, 605), (2, "Too deep", 1, 500),
                     (0, "First thing of 2", 2, 745)], in: $0)
        }
        #expect(list.map(\.title) == ["First thing of 0", "First thing of 1", "Second thing of 1", "First thing of 2"])
        try #require(list.count == 4)
        #expect(list.map(\.level) == [0, 0, 1, 0] && list.map(\.place.page) == [0, 1, 1, 2])
        #expect(text.text(in: list[1].text).contains("First1") && text.text(in: list[1].text).contains("Second1"))
        #expect(!text.text(in: list[1].text).contains("First2") && !text.text(in: list[2].text).contains("First1"))
        #expect(text.quote(list[2].words)?.text == "Second thing of 1")
    }

    /// As in a book's chapter, or a journal's file.
    @Test func oneEntryOverAllOthersIsNotASection() throws {
        let list = try plain().sections {
            outline([(0, "The paper's own title", 0, 780), (1, "First thing of 0", 0, 745), (1, "First thing of 1", 1, 745), (1, "First thing of 2", 2, 745)], in: $0)
        }.list
        #expect(list.map(\.title) == ["First thing of 0", "First thing of 1", "First thing of 2"] && list.allSatisfy { $0.level == 0 })
    }

    @Test(arguments: ["nowhere", "firstPage", "outOfOrder", "tooFew"]) func anOutlineOfNoUseIsNotUsed(_ kind: String) throws {
        let list = try plain().sections { document in
            let entries: [(depth: Int, title: String, page: Int?, y: Double)] = switch kind {
            case "nowhere": [(0, "First thing of 0", nil, 0), (0, "First thing of 1", nil, 0), (0, "First thing of 2", nil, 0), (0, "Second", 1, 605)]
            case "firstPage": (0..<4).map { (0, "Part \($0)", 0, 800) }
            case "outOfOrder": [(0, "First thing of 2", 2, 745), (0, "First thing of 0", 0, 745), (0, "First thing of 1", 1, 745), (0, "Second thing of 0", 0, 605)]
            default: [(0, "First thing of 0", 0, 745), (0, "First thing of 1", 1, 745)]
            }
            outline(entries, in: document)
        }.list
        #expect(list.isEmpty)
    }

    /// LaTeX leaves this in the titles of some papers with bold mathematics.
    @Test func aTitleIsClean() throws {
        let list = try plain().sections {
            outline([(0, "First  thing\nof 0", 0, 745), (0, "Solution of (qbold0mu mumu 2005/06/28 ver: 1.3 subfig package(z))", 1, 745), (0, "Last", 2, 745)], in: $0)
        }.list
        #expect(list.map(\.title) == ["First thing of 0", "Solution of (q(z))", "Last"])
    }

    @Test func numberedHeadingsWithoutAnOutline() throws {
        var paper = Paper()
        paper.line("On paper", size: 18)
        paper.heading("Abstract")
        paper.words(6)
        for (index, title) in ["1 Introduction", "2 Methods", "2.1 Setting up", "2.2 Measuring what is there", "3 Results", "References"].enumerated() {
            paper.heading(title, size: title.contains(".") ? 10.5 : 12)
            paper.words(20, about: "topic\(index)")
        }
        let (list, text) = try paper.sections()
        #expect(list.map(\.title) == ["Abstract", "1 Introduction", "2 Methods", "2.1 Setting up", "2.2 Measuring what is there", "3 Results", "References"])
        try #require(list.count == 7)
        #expect(list.map(\.level) == [0, 0, 0, 1, 1, 0, 0])
        #expect(text.text(in: list[3].text).contains("topic2") && !text.text(in: list[3].text).contains("topic3"))
        #expect(text.quote(list[4].words)?.text == "2.2 Measuring what is there")
    }

    /// Capitals of the text's own size, as physics journals set them, with lettered parts.
    @Test func romanHeadings() throws {
        var paper = Paper(columns: 2)
        for title in ["I. INTRODUCTION", "II. OBSERVATION", "A. The first detector", "B. The second detector", "III. OUTLOOK"] {
            paper.heading(title, size: 10)
            paper.words(24)
        }
        let list = try paper.sections().list
        #expect(list.map(\.title) == ["I. INTRODUCTION", "II. OBSERVATION", "A. The first detector", "B. The second detector", "III. OUTLOOK"])
        #expect(list.map(\.level) == [0, 0, 1, 1, 0])
    }

    /// In smaller capitals than the text, over two lines, with parts as small.
    @Test func smallRomanHeadings() throws {
        var paper = Paper()
        for title in ["I. INTRODUCTION", "II. ONE FOCUS", "A. The first model", "B. The second model", "III. OUTLOOK"] {
            paper.heading(title, size: 9)
            paper.words(24)
        }
        #expect(try paper.sections().list.map(\.level) == [0, 0, 1, 1, 0])
    }

    /// Bold words at the start of a paragraph.
    @Test func wordsThatRunInAreNoHeading() throws {
        var paper = Paper()
        for title in ["1 Introduction", "2 Methods", "3 Results"] {
            paper.heading(title)
            paper.words(20)
        }
        paper.heading("Acknowledgements")
        paper.pdf.lines.append(.init(page: 1, x: 170, y: paper.pdf.lines.last!.y, text: "We are grateful to all who read it."))
        paper.words(3)
        #expect(paper.pdf.lines.last?.page == 1)
        #expect(try paper.sections().list.map(\.title) == ["1 Introduction", "2 Methods", "3 Results"])
    }

    /// Its own list of contents is not where its sections are.
    @Test func aPaperWithItsOwnContents() throws {
        var paper = Paper()
        paper.heading("Contents")
        for line in ["1 Introduction 2", "2 Methods 2", "3 Results 3", "A Proofs 3"] { paper.line(line) }
        paper.turn()
        for title in ["1 Introduction", "2 Methods", "3 Results", "A Proofs", "B Data"] {
            paper.heading(title)
            paper.words(24)
        }
        let list = try paper.sections().list
        #expect(list.map(\.title) == ["1 Introduction", "2 Methods", "3 Results", "A Proofs", "B Data"] && list.allSatisfy { $0.place.page > 0 })
    }

    /// What stands around a paper's sections doesn't tell what is in it.
    @Test func onlyTheEndsAreNoContents() throws {
        var paper = Paper()
        for title in ["Abstract", "Acknowledgements", "References"] {
            paper.heading(title)
            paper.words(20)
        }
        #expect(try paper.sections().list.isEmpty)
    }

    @Test func aNumberedListIsNoContents() throws {
        var paper = Paper()
        paper.words(10)
        for item in ["1. Wash the sheet", "2. Dry the sheet", "3. Press the sheet", "4. Look at the sheet"] { paper.line(item, indent: 12) }
        paper.words(30)
        for row in ["1 Adam 0.93 0.94", "2 Eve 0.91 0.90", "3 Cain 0.77 0.71", "x = 2 y + 1 (3)"] { paper.line(row) }
        paper.words(30)
        #expect(try paper.sections().list.isEmpty)
    }

    @Test func aMissingNumberMeansNoContents() throws {
        var paper = Paper()
        for title in ["1 Introduction", "2 Methods", "4 Results", "5 Discussion"] {
            paper.heading(title)
            paper.words(20)
        }
        #expect(try paper.sections().list.isEmpty)
    }

    /// One in each column of a page: each has the text under it, and its own place.
    @Test func twoColumns() throws {
        var paper = Paper(columns: 2)
        for (index, title) in ["1 Introduction", "2 Methods", "3 Results", "4 Discussion"].enumerated() {
            paper.heading(title)
            paper.words(20, about: "topic\(index)")
            paper.turn()
        }
        let (list, text) = try paper.sections()
        #expect(list.map(\.title) == ["1 Introduction", "2 Methods", "3 Results", "4 Discussion"])
        #expect(list.map(\.place.page) == [0, 0, 1, 1])
        #expect((list.first?.place.x ?? 999) < 100 && (list.dropFirst().first?.place.x ?? 0) > 250)
        for (index, section) in list.enumerated() {
            let own = text.text(in: section.text)
            #expect(own.contains("topic\(index)") && !own.contains("topic\(index + 1)"))
        }
    }

    @Test func wordsAloneHaveNoContents() throws {
        var paper = Paper()
        paper.words(90)
        #expect(try paper.sections().list.isEmpty)
    }

    /// As journals of medicine have them.
    @Test func knownHeadingsWithoutNumbers() throws {
        var paper = Paper()
        paper.line("Our Own Title", size: 14)
        for title in ["Introduction", "Methods", "Something of our own", "Results", "Discussion", "References"] {
            paper.heading(title, size: 14)
            paper.words(20)
        }
        paper.heading("A line in another size", size: 16)
        // A section between them that is set as they are belongs too: without it the others would seem to say what it says.
        #expect(try paper.sections().list.map(\.title) == ["Introduction", "Methods", "Something of our own", "Results", "Discussion", "References"])
    }

    /// At the text's own size nothing tells another title from a short line.
    @Test func knownHeadingsNoLargerThanTheText() throws {
        var paper = Paper()
        for title in ["INTRODUCTION", "METHODS", "Wet and dry", "RESULTS", "DISCUSSION"] {
            paper.heading(title, size: 10)
            paper.words(20)
        }
        #expect(try paper.sections().list.map(\.title) == ["INTRODUCTION", "METHODS", "RESULTS", "DISCUSSION"])
    }

    /// The second line is part of the title, and not of the section's text.
    @Test func aTitleOfTwoLines() throws {
        var paper = Paper()
        for title in ["1. Introduction", "2. A long title that has to go", "3. Results"] {
            paper.heading(title, size: 10)
            if title.hasPrefix("2") {
                paper.y += 4
                paper.line("on in the next line", size: 10)
                paper.y -= 4
            }
            paper.words(20)
        }
        #expect(try paper.sections().list.map(\.title) == ["1. Introduction", "2. A long title that has to go on in the next line", "3. Results"])
    }
}
