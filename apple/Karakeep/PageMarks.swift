import Foundation
import KarakeepKit
import WebKit

/// The Swift side of `PageMarks.js`: what goes in as arguments, and what may come back.
@MainActor
enum PageMarks {
    /// The page can neither see nor call anything in here.
    static let world = WKContentWorld.world(name: "karakeep")
    static let handlerName = "karakeep"

    static let script: WKUserScript = {
        guard let url = Bundle.main.url(forResource: "PageMarks", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            preconditionFailure("PageMarks.js is missing from the app")
        }
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world)
    }()

    static let applyBody = "karakeepMarks.apply(token, items, style)"
    static let clearBody = "karakeepMarks.clear()"

    /// Notes stay here: the script only learns whether there is one. A highlight without text can't be placed.
    static func arguments(token: Int, highlights: [Highlight]) -> [String: Any] {
        let items: [[String: Any]] = highlights.map {
            ["id": $0.id, "text": $0.text ?? "", "start": $0.startOffset, "end": $0.endOffset,
             "color": $0.color.rawValue, "note": note(of: $0) != nil]
        }
        return ["token": token, "items": items, "style": style]
    }

    static func note(of highlight: Highlight) -> String? {
        guard let note = highlight.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else { return nil }
        return note
    }

    private static let style: [String: Any] = {
        func shades(_ name: String) -> [String: String] {
            guard let token = Palette.tokens[name] else { preconditionFailure("Unknown colour token \(name)") }
            return ["light": token.light, "dark": token.dark]
        }
        let marks = Dictionary(uniqueKeysWithValues: HighlightColor.allCases.map { ($0.rawValue, shades("mark-\($0.rawValue)")) })
        return ["marks": marks, "note": shades("ink-muted")]
    }()

    enum Message: Equatable {
        /// The script has started in a new page.
        case ready
        case status(token: Int, found: Int, settled: Bool)
        /// A noted mark was clicked; `box` is in the web view, from its top left.
        case note(token: Int, id: Highlight.ID, box: CGRect)
        case scrolled
        /// The reader clicked or typed in the page.
        case touched

        /// Nil for anything malformed: this comes from a process that runs untrusted pages.
        init?(_ body: Any) {
            guard let body = body as? [String: Any], let type = body["type"] as? String else { return nil }
            switch type {
            case "status":
                guard let token = body["token"] as? Int, let found = body["found"] as? Int, found >= 0,
                      let settled = body["settled"] as? Bool else { return nil }
                self = .status(token: token, found: found, settled: settled)
            case "note":
                guard let token = body["token"] as? Int, let id = body["id"] as? String else { return nil }
                let numbers = ["x", "y", "width", "height"].compactMap { body[$0] as? Double }
                guard numbers.count == 4, numbers.allSatisfy({ $0.isFinite && abs($0) < 1_000_000 }),
                      numbers[2] >= 0, numbers[3] >= 0 else { return nil }
                self = .note(token: token, id: id,
                             box: CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]))
            case "ready": self = .ready
            case "scrolled": self = .scrolled
            case "touched": self = .touched
            default: return nil
            }
        }
    }
}
