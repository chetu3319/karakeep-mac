import KarakeepKit
import PDFKit

/// The lines of a page as PDFKit tells them, with where each is.
enum PDFLines {
    /// - Parameter sized: Tells the size of the letters too, which takes longer.
    nonisolated static func lines(of page: PDFPage, number: Int, sized: Bool = false) -> [TextLine] {
        guard let text = page.string else { return [] }
        let styled = sized ? page.attributedString : nil
        func line(_ box: CGRect, _ text: String, _ range: NSRange) -> TextLine {
            TextLine(page: number, box: box, text: text, range: range.location..<range.upperBound, size: styled.map { size(in: range, of: $0) } ?? 0)
        }
        var start = 0
        var found: [(line: PDFSelection, box: CGRect, text: String, range: NSRange)] = []
        for text in text.components(separatedBy: "\n") {
            let range = NSRange(location: start, length: text.utf16.count)
            if !text.allSatisfy(\.isWhitespace), let line = page.selection(for: range) {
                found.append((line, line.bounds(for: page), text, range))
            }
            start += range.length + 1
        }
        let usual = found.map(\.box.height).sorted().dropFirst(found.count / 2).first ?? 0
        return found.flatMap { selection, box, text, range -> [TextLine] in
            guard box.height > 1.6 * usual else { return [line(box, text, range)] }
            // Several lines told as one, such as a column of numbers.
            return selection.selectionsByLine().compactMap { part in
                part.string.map { line(part.bounds(for: page), $0, part.numberOfTextRanges(on: page) > 0 ? part.range(at: 0, on: page) : range) }
            }
        }
    }

    /// Of the largest letters: a title in small capitals has few of them.
    private nonisolated static func size(in range: NSRange, of text: NSAttributedString) -> Double {
        guard range.location >= 0, range.upperBound <= text.length else { return 0 }
        var size = 0.0
        text.enumerateAttribute(.font, in: range) { font, part, _ in
            #if os(macOS)
            let points = (font as? NSFont)?.pointSize ?? 0
            #else
            let points = (font as? UIFont)?.pointSize ?? 0
            #endif
            if points > size, (text.string as NSString).substring(with: part).contains(where: \.isLetter) { size = points }
        }
        return size
    }
}
