import AppKit
import KarakeepKit
import SwiftUI
import Testing
@testable import Karakeep

/// arXiv with one paper, whose file is the preview PDF.
private struct OnePaper: ArxivProviding {
    var fails = false

    func paper(_ id: ArxivID) async throws(KarakeepError) -> ArxivPaper? { PreviewPaper.paper }
    func pdf(_ id: ArxivID) async throws(KarakeepError) -> ArxivPDF {
        if fails { throw .paperUnavailable }
        return ArxivPDF(id: id, data: PreviewPDF.data(PreviewPDF.pages))
    }
    func dropPDF(_ id: ArxivID) async {}
}

private func link(_ address: String, title: String? = nil) -> Bookmark {
    Bookmark(id: "p1", createdAt: .now, title: title, content: .link(LinkContent(
        url: URL(string: address)!, title: "[2401.01234] On the Folding of Maps", imageAssetId: "picture-logo")))
}

@MainActor private func library(_ bookmark: Bookmark, _ arxiv: OnePaper = OnePaper()) async -> Library {
    let api = PreviewAPI(result: .success(User(id: "u", name: "T")), bookmarks: [bookmark])
    let library = Library(client: api, arxiv: arxiv)
    await library.load()
    library.selectedBookmarkID = bookmark.id
    return library
}

@MainActor @Suite struct PaperTests {
    @Test(arguments: ["https://arxiv.org/abs/2401.01234", "https://arxiv.org/html/2401.01234", "https://arxiv.org/pdf/2401.01234"])
    func everyFormOfLinkIsReadAsAPDF(address: String) throws {
        let bookmark = link(address)
        let file = PDFFile(bookmarkID: "p1", paper: try #require(ArxivID("2401.01234")))
        #expect(Reading(bookmark) == .pdf(file))
        #expect(DetailTab.web.title(for: Reading(bookmark)) == "PDF")
    }

    /// Attaching the file to the bookmark must not make the open reader a different one.
    @Test func theReadingDoesNotChangeWhenTheFileIsAttached() {
        let before = link("https://arxiv.org/abs/2401.01234")
        let after = Bookmark(id: "p1", createdAt: .now, title: "New", content: before.content,
                             assets: [AssetRef(id: "a1", assetType: "pdf")])
        #expect(Reading(before) == Reading(after))
    }

    @Test func otherPagesOfArxivStayWebPages() {
        #expect(DetailTab.web.title(for: Reading(link("https://arxiv.org/list/cs.CL/recent"))) == "Web")
    }

    @Test func aPaperOpensInTheReader() async throws {
        let library = await library(link("https://arxiv.org/abs/2401.01234"))
        guard case .pdf(let file) = Reading(library.bookmarks[0]) else { Issue.record("not a PDF"); return }
        let reader = PDFReader(file: file, library: library)
        reader.load()
        for _ in 0..<100 where reader.phase != .ready { try await Task.sleep(for: .milliseconds(20)) }
        #expect(reader.phase == .ready && reader.document?.pageCount == PreviewPDF.pages.count)
    }

    @Test func withoutArxivTheReaderSaysSo() async throws {
        let library = await library(link("https://arxiv.org/abs/2401.01234"), OnePaper(fails: true))
        guard case .pdf(let file) = Reading(library.bookmarks[0]) else { Issue.record("not a PDF"); return }
        let reader = PDFReader(file: file, library: library)
        reader.load()
        for _ in 0..<100 where reader.phase == .loading { try await Task.sleep(for: .milliseconds(20)) }
        #expect(reader.phase == .failed(.paperUnavailable))
    }

    /// Papers are looked up whichever tab shows, and the column holds them at any width.
    @Test(arguments: [400.0, 900.0]) func detailsShowThePaper(width: Double) async throws {
        let library = await library(link("https://arxiv.org/abs/2401.01234"))
        let host = NSHostingView(rootView: DetailView(library: library).frame(width: width, height: 900))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 900),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        for _ in 0..<100 where library.papers.known.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(library.papers.known["p1"] == PreviewPaper.paper)
        let column = DetailColumn(bookmark: library.bookmarks[0], library: library, images: ImageCache())
        let size = NSHostingController(rootView: column).sizeThatFits(in: CGSize(width: width, height: 100_000))
        #expect(size.width <= width && size.height > 300)

        guard ProcessInfo.processInfo.environment["PAPER_SHOTS"] != nil else { return }
        // The column itself, as the last tab chosen in the app may be PDF.
        let shot = NSHostingView(rootView: column.frame(width: width, height: 900, alignment: .top).background(Color.kk.paperRaised))
        window.contentView = shot
        for dark in [false, true] {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            try await Task.sleep(for: .milliseconds(300))
            let bitmap = try #require(shot.bitmapImageRepForCachingDisplay(in: shot.bounds))
            shot.cacheDisplay(in: shot.bounds, to: bitmap)
            Attachment.record(try #require(bitmap.representation(using: .png, properties: [:])),
                              named: "paper-\(Int(width))-\(dark ? "dark" : "light").png")
        }
    }
}
