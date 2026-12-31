// Prints the sections the app finds in PDFs, to compare with the papers. It sends nothing anywhere. What came of it is in
// docs/superpowers/plans/2026-12-31-contents-samples.md.
//
// `scripts/contents-sections.sh FILE…` does it.

import KarakeepKit
import PDFKit

@main struct Show {
    static func main() {
        // To check the headings against the files' own outlines.
        let withoutOutline = CommandLine.arguments.contains("--without-outline")
        for path in CommandLine.arguments.dropFirst() where !path.hasPrefix("--") {
            guard let document = PDFDocument(url: URL(fileURLWithPath: path)) else { print("== can't read \(path)"); continue }
            // Without one at all, the file's own is read again.
            if withoutOutline { document.outlineRoot = PDFOutline() }
            let text = PDFText(pages: (0..<document.pageCount).map { document.page(at: $0)?.string ?? "" })
            let start = ContinuousClock.now
            let sections = PDFOutlineReader.sections(of: document, text: text)
            let time = ContinuousClock.now - start
            print("== \((path as NSString).lastPathComponent): \(document.pageCount) pages, \(sections.count) sections, \(time.formatted(.units(allowed: [.milliseconds])))")
            for section in sections {
                let words = text.quote(section.words)?.text.replacingOccurrences(of: "\n", with: " / ") ?? "–"
                let shown = words == section.title ? "" : "   ⟨\(words)⟩"
                print("   \(String(repeating: "    ", count: section.level))\(section.title)  p\(section.place.page + 1)  \(section.text.count)\(shown)")
            }
        }
    }
}
