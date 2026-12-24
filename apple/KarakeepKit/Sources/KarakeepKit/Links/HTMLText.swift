import Foundation

/// The words of a fragment of HTML, such as a post's. The system's HTML import is not used, as it runs WebKit.
enum HTMLText {
    private static let entities = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}",
                                   "mdash": "—", "ndash": "–", "hellip": "…"]

    static func plain(_ html: String) -> String {
        var text = html
            .replacing(/<!--.*?-->/.dotMatchesNewlines(), with: "")
            .replacing(/<(?:script\b.*?(?:<\/script\s*>|\z)|style\b.*?(?:<\/style\s*>|\z))/.ignoresCase().dotMatchesNewlines(),
                       with: "")
        // Line breaks in the source are only spaces; the tags say where lines end.
        text = text.replacing(/[ \t\r\n]+/, with: " ")
            .replacing(/<br\b[^>]*>/.ignoresCase(), with: "\n")
            .replacing(/<\/p\s*>/.ignoresCase(), with: "\n\n")
            .replacing(/<\/?[a-zA-Z][^>]*>/, with: "")
            .replacing(/\ *\n\ */, with: "\n")
            .replacing(/\n{3,}/, with: "\n\n")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \n"))
        // In one pass, so that "&amp;lt;" stays "&lt;".
        return text.replacing(/&(#[xX][0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);/) { match in
            decoded(match.1) ?? String(match.0)
        }
    }

    private static func decoded(_ name: Substring) -> String? {
        guard name.hasPrefix("#") else { return entities[String(name)] }
        var digits = name.dropFirst()
        let isHex = digits.first == "x" || digits.first == "X"
        if isHex { digits = digits.dropFirst() }
        return UInt32(digits, radix: isHex ? 16 : 10).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
    }
}
