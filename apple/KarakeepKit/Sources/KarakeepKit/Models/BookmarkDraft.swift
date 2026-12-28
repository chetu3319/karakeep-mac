import Foundation

/// The editor keeps the original text. Only the interpretation changes as links come and go.
public struct BookmarkDraft: Sendable {
    public enum Content: Sendable, Equatable {
        case note
        case multipleLinks
        case link(URL, note: String?)
    }

    /// Nil lets the editor follow the page title. An empty string means the reader cleared it.
    public var title: String?
    public var text: String {
        didSet { content = Self.interpret(text) }
    }
    public private(set) var content: Content

    public init(text: String = "", title: String? = nil) {
        self.text = text
        self.title = title
        content = Self.interpret(text)
    }

    public var url: URL? {
        if case .link(let url, _) = content { return url }
        return nil
    }

    public var lengthWarning: String? {
        switch content {
        case .note, .multipleLinks:
            return Self.lengthWarning(title: title, text: text)
        case .link(let url, let note):
            if let warning = Self.lengthWarning(title: title, text: "") { return warning }
            if url.absoluteString.utf16.count > 50_000 { return "Keep the link within 50,000 characters." }
            if let note, note.utf16.count > 50_000 { return "Keep the link’s note within 50,000 characters." }
        }
        return nil
    }

    /// The server's limits for a note, whatever is in it.
    public static func lengthWarning(title: String?, text: String) -> String? {
        if let title, title.utf16.count > 1_000 { return "Keep the title within 1,000 characters." }
        if text.utf16.count > 100_000 { return "Keep the note within 100,000 characters." }
        return nil
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    private static func interpret(_ text: String) -> Content {
        // Use the system's ranges for prose. Parse the original spelling so a bare domain defaults to HTTPS.
        var first: (url: URL, range: Range<String.Index>)?
        var search = NSRange(text.startIndex..., in: text)
        while let match = detector?.firstMatch(in: text, range: search) {
            let end = NSMaxRange(match.range)
            search = NSRange(location: end, length: NSMaxRange(search) - end)
            guard let detected = match.url, LinkPolicy.isWeb(detected),
                  let range = Range(match.range, in: text) else { continue }
            // The detector can join two addresses separated by a comma or semicolon.
            if text[range].contains(/[,;]https?:\/\//.ignoresCase()) { return .multipleLinks }
            guard let url = LinkAddress.url(from: String(text[range])) else { continue }
            if first != nil { return .multipleLinks }
            first = (url, range)
        }
        if let first {
            return .link(first.url, note: remainingText(in: text, removing: first.range))
        }
        // The system misses some standalone addresses, including local servers.
        guard let url = LinkAddress.url(from: text), let host = url.host() else { return .note }
        // A dotted version number is a note, even if it parses as a hostname.
        if !host.contains(where: \.isLetter), !host.contains(":"), host.split(separator: ".").count != 4 {
            return .note
        }
        return .link(url, note: nil)
    }

    /// Remove the link and its immediate delimiters, preserving the writer's paragraphs and indentation.
    private static func remainingText(in text: String, removing range: Range<String.Index>) -> String? {
        var before = text[..<range.lowerBound]
        var after = text[range.upperBound...]
        if let opening = before.last, let closing = after.first,
           ["(": ")", "[": "]", "<": ">", "\"": "\""][opening] == closing {
            before.removeLast()
            after.removeFirst()
        }
        // Trim separators only at the cut. A question mark at the end of the writer's words belongs there.
        if before.allSatisfy(\.isWhitespace) {
            let tail = after.drop(while: { $0.isWhitespace || ",.;:!?–—-".contains($0) })
            return Bookmark.clean(String(tail))
        }
        if after.allSatisfy({ $0.isWhitespace || ".,;:!?".contains($0) }) {
            let head = Bookmark.clean(String(before))
            if let head, let last = head.last, ":–—-".contains(last) { return Bookmark.clean(String(head.dropLast())) }
            return head
        }
        while let last = before.last, last.isWhitespace && !last.isNewline { before.removeLast() }
        if before.last?.isNewline == true {
            after = after.drop(while: { $0.isWhitespace && !$0.isNewline })
            if after.first?.isNewline == true { after.removeFirst() }
        } else if !before.isEmpty, after.first?.isWhitespace != true, after.first?.isPunctuation != true {
            return Bookmark.clean(String(before) + " " + after)
        }
        return Bookmark.clean(String(before) + after)
    }
}
