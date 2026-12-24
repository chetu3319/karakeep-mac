import Foundation
import PDFKit
import Testing
@testable import KarakeepKit

private let port = ProcessInfo.processInfo.environment["PAPER_SERVER_PORT"]

/// Trusts the stand-in server's own certificate.
private final class Trusting: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.host == "localhost", let trust = challenge.protectionSpace.serverTrust else {
            return (.performDefaultHandling, nil)
        }
        return (.useCredential, URLCredential(trust: trust))
    }
}

/// Real papers from arXiv, saved to `scripts/paper-server.py`. Skipped unless that is running.
@MainActor @Suite(.enabled(if: port != nil), .serialized) struct LivePaperTests {
    @Test(.timeLimit(.minutes(2))) func everyWayOfSavingAPaperEndsUpTheSame() async throws {
        let session = URLSession(configuration: .ephemeral, delegate: Trusting(), delegateQueue: nil)
        let address = try ServerAddress.parse("https://localhost:\(try #require(port))")
        let client = KarakeepClient(address: address, apiKey: "none", session: session)
        let folder = URL.temporaryDirectory.appending(path: "live-papers-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(client: client, arxiv: ArxivService(directory: folder))
        await library.load()
        try #require(library.bookmarks.count == 4)

        for bookmark in library.bookmarks { await library.papers.look(up: bookmark) }
        #expect(library.papers.known.count == 4)
        for id in ["abs", "html"] {
            let bookmark = try #require(library.bookmarks.first { $0.id == id })
            let data = try await library.papers.pdf(try #require(bookmark.arxivID), for: bookmark)
            #expect((PDFDocument(data: data)?.pageCount ?? 0) > 5)
        }
        for _ in 0..<100 where library.bookmarks.prefix(2).contains(where: { $0.assets.isEmpty }) {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(library.papers.unsaved.isEmpty)
        // What another device would now get.
        for (id, title) in [("abs", "Attention Is All You Need"), ("html", "Adam: A Method for Stochastic Optimization"),
                            ("pdf", "Attention Is All You Need"), ("file", "Attention Is All You Need")] {
            let saved = try await client.bookmark(id: id)
            #expect(saved.title == title)
            switch saved.content {
            case .link(let link):
                #expect((link.description?.count ?? 0) > 300 && link.author != nil && link.datePublished != nil)
                #expect(saved.assets.map(\.assetType) == ["pdf"])
                #expect(saved.assets.first?.fileName?.hasPrefix("arXiv 1") == true)
            default:
                #expect(saved.summary?.contains("Transformer") == true && saved.assets.count == 1)
            }
        }
    }
}
