import AppKit
import SwiftUI
import Testing
import KarakeepKit
@testable import Karakeep

@MainActor @Suite struct BookmarkRowTests {
    /// One-line, two-line and overlong titles, with and without a domain, all give the same row height.
    @Test func everyRowIsTheSameHeight() {
        let long = "Autonomous blood suction on a continuum robot integrated with the da Vinci system"
        let url = URL(string: "https://example.test/a")!
        let rows = [
            Bookmark(id: "1", createdAt: .now, title: "Short", content: .link(LinkContent(url: url))),
            Bookmark(id: "2", createdAt: .now, title: "Expanding the horizon of physical autonomy", content: .link(LinkContent(url: url))),
            Bookmark(id: "3", createdAt: .now, title: long + " " + long, content: .link(LinkContent(url: url))),
            Bookmark(id: "4", createdAt: .now, content: .text(TextContent(text: "Note"))),
            Bookmark(id: "5", createdAt: .now, content: .text(TextContent(text: long))),
        ]
        let heights = rows.map { NSHostingView(rootView: BookmarkRow(bookmark: $0).frame(width: 280)).fittingSize.height }
        #expect(Set(heights).count == 1, "\(heights)")
        #expect(heights[0] > 50)
    }
}
