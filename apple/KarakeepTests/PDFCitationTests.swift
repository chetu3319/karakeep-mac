import AppKit
import KarakeepKit
import PDFKit
import Testing
@testable import Karakeep

/// A PDF of single lines, each put where it is wanted, with links in it.
struct LinkedPDF {
    struct Line {
        let page: Int
        let x: Double
        let y: Double
        let text: String
        var size = 10.0
    }
    enum Target {
        /// Where a name in `names` leads, or a place told in the link itself.
        case name(String), place(Int, Double?, Double), site(String)
    }
    /// Words of the line at that number, and where they lead.
    typealias Link = (line: Int, words: String, to: Target)

    var lines: [Line]
    var links: [Link] = []
    var names: [String: (page: Int, x: Double?, y: Double)] = [:]

    private static func width(_ text: String, _ size: Double) -> Double {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font])), nil, nil, nil)
    }

    /// Written out by hand, as Core Graphics leaves the names of places out. Objects 1 to 3 are the catalog, the pages and the font;
    /// each page has two of its own after them.
    func data() -> Data {
        func escaped(_ text: String) -> String { text.replacing("(", with: "\\(").replacing(")", with: "\\)") }
        func object(ofPage page: Int) -> Int { 4 + 2 * page }
        func place(_ page: Int, _ x: Double?, _ y: Double) -> String {
            "[\(object(ofPage: page)) 0 R " + (x.map { "/XYZ \($0) \(y) null]" } ?? "/FitH \(y)]")
        }
        let count = (lines.map(\.page).max() ?? 0) + 1
        let tree = names.sorted { $0.key < $1.key }.map { "(\($0.key)) << /D \(place($0.value.page, $0.value.x, $0.value.y)) >>" }
        var objects = [
            "<< /Type /Catalog /Pages 2 0 R /Names << /Dests << /Kids [<< /Names [\(tree.joined(separator: " "))] >>] >> >> >>",
            "<< /Type /Pages /Count \(count) /Kids [\((0..<count).map { "\(object(ofPage: $0)) 0 R" }.joined(separator: " "))] >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        ]
        for page in 0..<count {
            let annotations = links.filter { lines[$0.line].page == page }.map { link in
                let line = lines[link.line]
                let left = line.x + Self.width(line.text.components(separatedBy: link.words)[0], line.size)
                let action = switch link.to {
                case .name(let name): "/A << /S /GoTo /D (\(name)) >>"
                case .place(let page, let x, let y): "/Dest \(place(page, x, y))"
                case .site(let address): "/A << /S /URI /URI (\(address)) >>"
                }
                return "<< /Type /Annot /Subtype /Link /Border [0 0 0] /Rect [\(left - 1) \(line.y - 3) "
                    + "\(left + Self.width(link.words, line.size) + 1) \(line.y + line.size - 1)] \(action) >>"
            }
            let text = lines.filter { $0.page == page }.map { "BT /F \($0.size) Tf \($0.x) \($0.y) Td (\(escaped($0.text))) Tj ET" }.joined(separator: "\n")
            objects.append("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /Resources << /Font << /F 3 0 R >> >> "
                + "/Contents \(object(ofPage: page) + 1) 0 R /Annots [\(annotations.joined(separator: " "))] >>")
            objects.append("<< /Length \(text.utf8.count) >>\nstream\n\(text)\nendstream")
        }
        var file = "%PDF-1.7\n"
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(file.utf8.count)
            file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let table = file.utf8.count
        file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
            + offsets.map { String(format: "%010d 00000 n \n", $0) }.joined()
            + "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(table)\n%%EOF\n"
        return Data(file.utf8)
    }

    @MainActor func document() throws -> PDFDocument { try #require(PDFDocument(data: data())) }
}

@MainActor @Suite struct PDFCitationTests {
    private static let numbered = [
        LinkedPDF.Line(page: 0, x: 50, y: 700, text: "Paper folds along its grain [1], as others say [2, 3]. See Section 2 and"),
        LinkedPDF.Line(page: 0, x: 50, y: 688, text: "the site of the mill. Later work agrees [1]."),
        LinkedPDF.Line(page: 1, x: 50, y: 700, text: "References", size: 14),
        LinkedPDF.Line(page: 1, x: 50, y: 680, text: "[1] Ada One. On folding, with"),
        LinkedPDF.Line(page: 1, x: 66, y: 668, text: "a second line. 2001."),
        LinkedPDF.Line(page: 1, x: 50, y: 656, text: "[2] Bo Two. On tearing. 2002."),
        LinkedPDF.Line(page: 1, x: 50, y: 644, text: "[3] Cy Three. On rain. 2003."),
    ]
    private static let names: [String: (page: Int, x: Double?, y: Double)] = [
        "cite.one": (1, 45, 692), "cite.two": (1, 45, 668), "cite.three": (1, 45, 656), "section.2": (1, 45, 716),
    ]

    private func links(_ document: PDFDocument, page: Int = 0) throws -> [PDFAnnotation] {
        try #require(document.page(at: page)).annotations.filter { $0.type == "Link" }
            .sorted { ($0.bounds.midY, $1.bounds.minX) > ($1.bounds.midY, $0.bounds.minX) }
    }

    private func words(_ citation: Citation?, in document: PDFDocument) -> [String]? {
        citation?.spans.map { span in
            ((document.page(at: span.page)?.string ?? "") as NSString).substring(with: NSRange(span.range))
        }
    }

    @Test func eachLinkOpensItsOwnReference() throws {
        let document = try LinkedPDF(lines: Self.numbered, links: [
            (0, "1", .name("cite.one")), (0, "2", .name("cite.two")), (0, "3", .name("cite.three")), (1, "1", .name("cite.one")),
        ], names: Self.names).document()
        let links = try links(document)
        try #require(links.count == 4)
        let citations = PDFCitations(document)
        let found = links.map { citations.citation(for: $0) }
        #expect(found.map { $0?.reference } == [
            "[1] Ada One. On folding, with a second line. 2001.", "[2] Bo Two. On tearing. 2002.",
            "[3] Cy Three. On rain. 2003.", "[1] Ada One. On folding, with a second line. 2001.",
        ])
        #expect(found.map { words($0, in: document) } == [["1"], ["2"], ["3"], ["1"]])
        #expect(found[1]?.destination.page == 1 && found[1]?.destination.y == 668)
    }

    @Test func otherLinksAreNotCitations() throws {
        let document = try LinkedPDF(lines: Self.numbered, links: [
            (0, "Section 2", .name("section.2")), (1, "the site", .site("https://example.com/cite.html")),
        ], names: Self.names).document()
        let links = try links(document)
        try #require(links.count == 2)
        let citations = PDFCitations(document)
        #expect(links.allSatisfy { citations.citation(for: $0) == nil })
    }

    @Test func aLinkWithoutANameCountsIfItLeadsIntoTheList() throws {
        let document = try LinkedPDF(lines: Self.numbered, links: [
            (0, "1", .place(1, 48, 690)), (0, "3", .place(1, 48, 654)), (0, "Section 2", .place(1, 48, 716)), (1, "mill", .place(0, 48, 710)),
        ]).document()
        let links = try links(document)
        try #require(links.count == 4)
        let citations = PDFCitations(document)
        #expect(links.map { citations.citation(for: $0)?.reference } == [
            "[1] Ada One. On folding, with a second line. 2001.", "[3] Cy Three. On rain. 2003.", nil, nil,
        ])
    }

    /// Lines that fill a column, every other one set further in.
    private func filler(page: Int = 0, x: Double, from top: Double, count: Int) -> [LinkedPDF.Line] {
        (0..<count).map { number in
            LinkedPDF.Line(page: page, x: number.isMultiple(of: 2) ? x : x + 10, y: top - Double(number) * 12, text: "More of it, on the way down the page.")
        }
    }

    @Test func authorsAndYearsInTwoColumns() throws {
        var lines = [
            LinkedPDF.Line(page: 0, x: 50, y: 700, text: "It tears (Smith et al., 2020; Lee,"),
            LinkedPDF.Line(page: 0, x: 50, y: 688, text: "2021), or so it is said."),
        ]
        lines += filler(x: 50, from: 676, count: 38)
        lines += [
            LinkedPDF.Line(page: 0, x: 50, y: 200, text: "References", size: 14),
            LinkedPDF.Line(page: 0, x: 50, y: 180, text: "K. Lee. 2021. On tearing,"),
            LinkedPDF.Line(page: 0, x: 60, y: 168, text: "in a journal that is"),
            LinkedPDF.Line(page: 0, x: 320, y: 700, text: "long. Volume 3."),
            LinkedPDF.Line(page: 0, x: 310, y: 688, text: "J. Smith and others. 2020."),
            LinkedPDF.Line(page: 0, x: 320, y: 676, text: "On folding."),
        ]
        lines += filler(x: 310, from: 664, count: 40)
        let document = try LinkedPDF(lines: lines, links: [
            (0, "Smith et al.", .name("cite.smith")), (0, "2020", .name("cite.smith")), (0, "Lee,", .name("cite.lee")), (1, "2021", .name("cite.lee")),
        ], names: ["cite.lee": (0, 45, 192), "cite.smith": (0, 305, 700)]).document()
        let links = try links(document)
        try #require(links.count == 4)
        let citations = PDFCitations(document)
        let found = links.map { citations.citation(for: $0) }
        let smith = "J. Smith and others. 2020. On folding.", lee = "K. Lee. 2021. On tearing, in a journal that is long. Volume 3."
        #expect(found.map { $0?.reference } == [smith, smith, lee, lee])
        // Both parts, whichever is pressed.
        #expect(words(found[0], in: document) == ["Smith et al.", "2020"])
        #expect(words(found[2], in: document) == ["Lee,", "2021"])
        #expect(found[0] == found[1] && found[2] == found[3])
    }

    @Test func aPublishersOwnNameCountsIfItLeadsIntoTheList() throws {
        let document = try LinkedPDF(lines: Self.numbered, links: [
            (0, "1", .name("bib1")), (0, "2", .name("page.2")), (0, "Section 2", .name("bib")),
        ], names: ["bib1": (1, 45, 692), "page.2": (1, 45, 692), "bib": (1, 45, 716)]).document()
        let citations = PDFCitations(document)
        #expect(try links(document).map { citations.citation(for: $0)?.reference } == ["[1] Ada One. On folding, with a second line. 2001.", nil, nil])
    }

    @Test func aPlaceWithoutAColumnIsFoundByTheWords() throws {
        var lines = [LinkedPDF.Line(page: 0, x: 50, y: 700, text: "It tears (Smith et al., 2020; Lee, 2020).")]
        lines += filler(page: 1, x: 50, from: 700, count: 9) + filler(page: 1, x: 310, from: 700, count: 9)
        lines += [
            LinkedPDF.Line(page: 1, x: 50, y: 590, text: "Lee, K. On tearing. 2020."),
            LinkedPDF.Line(page: 1, x: 310, y: 590, text: "Smith, J. On folding. 2020."),
        ]
        let document = try LinkedPDF(lines: lines, links: [
            (0, "Smith et al., 2020", .name("cite.smith")), (0, "Lee, 2020", .name("cite.lee")),
        ], names: ["cite.lee": (1, nil, 602), "cite.smith": (1, nil, 602), "cite.more": (1, nil, 712)]).document()
        let citations = PDFCitations(document)
        let found = try links(document).map { citations.citation(for: $0)?.reference }
        #expect(found == ["Smith, J. On folding. 2020.", "Lee, K. On tearing. 2020."])
    }
}
