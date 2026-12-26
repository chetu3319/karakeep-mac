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

    static let applyBody = "karakeepMarks.apply(token, items, style, open)"
    static let clearBody = "karakeepMarks.clear()"
    static let followBody = "karakeepMarks.follow(open)"
    static let seekBody = "karakeepMarks.seek(id)"
    static let takeBody = "return karakeepMarks.take()"

    /// A highlight to be marked, as the script needs it. A highlight without text can't be placed.
    struct Item: Equatable {
        let id: String
        var text = ""
        var start = 0
        var end = 0
        var prefix = ""
        var suffix = ""
        /// Where in the page's text it was made, while that page is open; -1 if it wasn't.
        var at = -1
        var color = HighlightColor.yellow
        /// The note itself stays here.
        var hasNote = false
        /// Not on the server yet.
        var isPending = false

        init(_ mark: HighlightKeeper.Mark, at place: Int?) {
            id = mark.id
            text = mark.text ?? ""
            start = mark.stored?.startOffset ?? mark.quote?.startOffset ?? 0
            end = mark.stored?.endOffset ?? mark.quote?.endOffset ?? 0
            prefix = mark.stored?.prefix ?? mark.quote?.prefix ?? ""
            suffix = mark.stored?.suffix ?? mark.quote?.suffix ?? ""
            at = place ?? -1
            color = mark.color
            hasNote = mark.note != nil
            isPending = mark.isPending
        }

        fileprivate var argument: [String: Any] {
            ["id": id, "text": text, "start": start, "end": end, "prefix": prefix, "suffix": suffix, "at": at,
             "color": color.rawValue, "note": hasNote, "pending": isPending]
        }
    }

    static func arguments(token: Int, items: [Item], open: String?) -> [String: Any] {
        ["token": token, "items": items.map(\.argument), "style": style, "open": openArgument(open)]
    }

    static func openArgument(_ id: String?) -> Any { id ?? NSNull() }

    /// What was selected, and where in the page's text. Nil for anything malformed or beyond reason.
    static func taken(_ body: Any?) -> (quote: Quote, at: Int)? {
        guard let body = body as? [String: Any], let text = body["text"] as? String, text.nonBlank != nil,
              text.utf16.count <= 100_000, let start = body["start"] as? Int, let end = body["end"] as? Int,
              let at = body["at"] as? Int, start >= 0, at >= 0, end - start == text.utf16.count,
              let prefix = body["prefix"] as? String, let suffix = body["suffix"] as? String,
              prefix.utf16.count <= 32, suffix.utf16.count <= 32 else { return nil }
        return (Quote(startOffset: start, endOffset: end, text: text, prefix: prefix, suffix: suffix), at)
    }

    /// The mark whose note shows, line by line, in the page's own coordinates.
    struct Spot: Equatable {
        let id: String
        let lines: [CGRect]
        /// How far the page was scrolled then.
        var scroll = CGPoint.zero
    }

    private static let style: [String: Any] = {
        func shades(_ name: String) -> [String: String] {
            guard let token = Palette.tokens[name] else { preconditionFailure("Unknown colour token \(name)") }
            return ["light": token.light, "dark": token.dark]
        }
        let marks = Dictionary(uniqueKeysWithValues: HighlightColor.allCases.map { ($0.rawValue, shades("mark-\($0.rawValue)")) })
        return ["marks": marks, "note": shades("ink-muted"), "ink": shades("ink")]
    }()

    enum Message: Equatable {
        /// The script has started in a new page.
        case ready
        /// Something of the page can be seen.
        case painted
        /// The page was clicked: on a mark, or elsewhere.
        case click(token: Int, id: String?)
        /// The mark asked for has been scrolled to, or is not on the page as far as can be told.
        case sought(id: String, found: Bool)
        /// The pointer is over a mark, or no longer.
        case pointed(token: Int, id: String?)
        /// Where the mark whose note shows is now; none if it isn't on the page.
        case layout(token: Int, spots: [Spot])
        /// There is selected text, with its box if that is in view; or there is none.
        case selection(CGRect?)
        case noSelection
        /// The reader clicked or typed in the page.
        case touched

        /// Nil for anything malformed: this comes from a process that runs untrusted pages.
        init?(_ body: Any) {
            guard let body = body as? [String: Any], let type = body["type"] as? String else { return nil }
            switch type {
            case "click", "pointed":
                guard let token = body["token"] as? Int else { return nil }
                let id = body["id"] as? String
                self = type == "click" ? .click(token: token, id: id) : .pointed(token: token, id: id)
            case "sought":
                guard let id = body["id"] as? String, let found = body["found"] as? Bool else { return nil }
                self = .sought(id: id, found: found)
            case "layout":
                guard let token = body["token"] as? Int,
                      let spots = body["spots"] as? [[String: Any]] else { return nil }
                let scroll = (body["scroll"] as? [Double]).flatMap { Self.box($0 + [0, 0]) }?.origin ?? .zero
                var read: [Spot] = []
                for spot in spots {
                    guard let id = spot["id"] as? String,
                          let lines = spot["lines"] as? [[Double]], !lines.isEmpty else { return nil }
                    let boxes = lines.compactMap(Self.box)
                    guard boxes.count == lines.count else { return nil }
                    read.append(Spot(id: id, lines: boxes, scroll: scroll))
                }
                self = .layout(token: token, spots: read)
            case "selection":
                if body["x"] == nil { self = .noSelection; return }
                guard let box = Self.box(["x", "y", "width", "height"].compactMap { body[$0] as? Double }) else { return nil }
                self = .selection(box.isEmpty ? nil : box)
            case "ready": self = .ready
            case "painted": self = .painted
            case "touched": self = .touched
            default: return nil
            }
        }

        private static func box(_ numbers: [Double]) -> CGRect? {
            guard numbers.count == 4, numbers.allSatisfy({ $0.isFinite && abs($0) < 10_000_000 }),
                  numbers[2] >= 0, numbers[3] >= 0 else { return nil }
            return CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
        }
    }
}
