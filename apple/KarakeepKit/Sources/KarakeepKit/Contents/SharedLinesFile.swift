import Foundation

/// The lines on a paper's sections as they are kept with its bookmark in Karakeep, for the reader's other devices. Karakeep takes no
/// JSON, so it is a small page that a person can read, with the data in it.
struct SharedLinesFile: Equatable {
    static let name = "karakeep-contents.html"
    static let type = "text/html"
    /// In bytes. Nothing larger is written or read.
    static let limit = 1024 * 1024

    /// What the PDF is known by (`SectionLineStore.key`).
    let pdf: String
    let titles: [String]
    let lines: [Int: String]

    init(pdf: String, titles: [String], lines: [Int: String]) {
        self.pdf = pdf
        self.titles = titles
        self.lines = lines
    }

    private struct Record: Codable {
        let format: Int
        let pdf: String
        let titles: [String]
        let lines: [Int: String]
    }

    private static let format = 1
    private static let start = "<script type=\"application/json\">"
    private static let end = "</script>"
    /// In characters. A line has some twenty words.
    private static let longest = 1000

    /// Nil unless it is all as this app writes it: it may come from anyone who can change the bookmark.
    init?(_ data: Data) {
        guard data.count <= Self.limit, let page = String(data: data, encoding: .utf8), let start = page.range(of: Self.start),
              let end = page.range(of: Self.end, range: start.upperBound..<page.endIndex),
              let record = try? JSONDecoder().decode(Record.self, from: Data(page[start.upperBound..<end.lowerBound].utf8)),
              record.format == Self.format else { return nil }
        self.init(pdf: record.pdf, titles: record.titles, lines: record.lines)
        guard canBeShown else { return nil }
    }

    /// Nil if it could not be read again.
    func data() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard canBeShown, let json = try? encoder.encode(Record(format: Self.format, pdf: pdf, titles: titles, lines: lines)) else { return nil }
        let rows = titles.enumerated().map { index, title in
            "<dt>\(Self.escaped(title))</dt>" + (lines[index].map { "\n<dd>\(Self.escaped($0))</dd>" } ?? "")
        }
        // In JSON a "<" can only be in a string, where this is the same.
        let page = """
            <!doctype html>
            <html>
            <head><meta charset="utf-8"><title>Contents</title></head>
            <body>
            <h1>Contents</h1>
            <p>A line on each section, written by Gemini. Karakeep for Mac and iPad keeps them here for your other devices.</p>
            <dl>
            \(rows.joined(separator: "\n"))
            </dl>
            \(Self.start)\(String(decoding: json, as: UTF8.self).replacing("<", with: "\\u003c"))\(Self.end)
            </body>
            </html>

            """
        let data = Data(page.utf8)
        return data.count <= Self.limit ? data : nil
    }

    private var canBeShown: Bool {
        !lines.isEmpty && lines.allSatisfy { titles.indices.contains($0) && $1.worded != nil && $1.count <= Self.longest }
    }

    private static func escaped(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
    }
}
