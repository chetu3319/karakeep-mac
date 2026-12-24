import KarakeepKit
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The chosen bookmark in one scrolling column, or a prompt to choose one.
struct DetailView: View {
    let library: Library
    @State private var images = ImageCache()
    @State private var fills = LinkFills()
    @AppStorage(DetailTab.storageKey) private var tab = DetailTab.details
    /// What is loaded, on screen or behind Details.
    @State private var opened: Reading?
    @State private var shelf = PDFShelf()

    var body: some View {
        Group {
            if let bookmark = library.selectedBookmark {
                let reading = Reading(bookmark)
                let shows = tab == .web && reading != nil
                ZStack {
                    if let reading, shows || opened == reading {
                        switch reading {
                        case .web(let link):
                            WebTab(link: link, library: library, isActive: shows)
                                .id(link)
                        case .pdf(let file):
                            PDFTab(file: file, library: library, shelf: shelf, isActive: shows)
                                .id(file)
                        }
                    }
                    if !shows {
                        ScrollView {
                            DetailColumn(bookmark: bookmark, library: library, images: images, fills: fills)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        // A new bookmark is a new column: it starts at the top, with nothing carried over.
                        .id(bookmark.id)
                    }
                }
                .toolbar {
                    if reading != nil {
                        // Always over this pane. The principal place is the middle of the window, which can be over the list.
                        ToolbarItem(placement: .primaryAction) { DetailTabPicker(tab: $tab, reading: reading) }
                    }
                }
                // Whichever tab shows, as this also saves a paper's details.
                .task(id: bookmark.id) { await library.papers.look(up: bookmark) }
                // Once opened, the page or file is kept for as long as its bookmark is chosen.
                .onChange(of: shows ? reading : nil, initial: true) { if let new = $1 { opened = new } }
                .onChange(of: reading) { if opened != $1 { opened = nil } }
            } else {
                Text("Select a bookmark")
                    .font(.kk.body)
                    .foregroundStyle(Color.kk.inkMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.kk.paperRaised)
    }
}

/// What a bookmark has to read in the pane, beside its details.
enum Reading: Hashable {
    case web(WebLink)
    case pdf(PDFFile)

    init?(_ bookmark: Bookmark) {
        if case .link = bookmark.content, let paper = bookmark.arxivID {
            self = .pdf(PDFFile(bookmarkID: bookmark.id, paper: paper))
        } else if let url = bookmark.webURL {
            self = .web(WebLink(bookmarkID: bookmark.id, url: url))
        } else if case .asset(let asset) = bookmark.content, bookmark.kind == .pdf {
            self = .pdf(PDFFile(bookmarkID: bookmark.id, assetID: asset.assetId))
        } else {
            return nil
        }
    }
}

/// Picture, kind, title, keys, the object and its sections; each only if the bookmark has it.
struct DetailColumn: View {
    let bookmark: Bookmark
    let library: Library
    let images: ImageCache
    var fills = LinkFills()
    @State private var pictureFailed = false
    @State private var found: LinkFill?

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space6) {
            if let id = pictureID, !pictureFailed {
                AssetImage(id: id, library: library, images: images) { pictureFailed = true }
            } else if pictureID == nil, let picture = fill?.picture {
                PictureFrame(image: picture)
            }
            VStack(alignment: .leading, spacing: Metrics.space2) {
                kindLine
                if showsTitle {
                    Text(title)
                        .font(.kk.readingTitle)
                        .foregroundStyle(Color.kk.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            keys
            if let paper {
                PaperSheet(paper: paper, bookmark: bookmark, isUnsaved: library.papers.unsaved.contains(bookmark.id))
            } else {
                BookmarkObject(bookmark: bookmark, siteIcon: fill?.icon)
            }
            // The abstract is on the sheet; saved as the summary for other devices, it would only be there twice.
            DetailSections(bookmark: bookmark, library: library, showsSummary: paper == nil || bookmark.summary != paper?.asSummary)
        }
        .frame(maxWidth: 680, alignment: .leading)
        .padding(Metrics.space8)
        .fillsGaps(of: bookmark, into: $found, remembering: fills)
    }

    /// What arXiv says of it, once that is known.
    private var paper: ArxivPaper? { library.papers.known[bookmark.id] }

    private var title: String {
        // The reader's own title, or arXiv's in place of a file name or "[1706.03762] …".
        if let paper { return BookmarkChange(filling: bookmark, from: paper).title ?? bookmark.displayTitle }
        return bookmark.displayTitle(filledFrom: fill?.details)
    }

    /// What the page itself gave for the parts Karakeep has not saved.
    private var fill: LinkFill? { found?.bookmark == bookmark ? found : fills[bookmark] }

    /// The saved picture of a link, or the image itself.
    private var pictureID: String? {
        switch bookmark.content {
        // Every page of arXiv has the same picture, its logo.
        case .link(let link): bookmark.arxivID == nil ? link.imageAssetId?.nonBlank : nil
        case .asset(let asset) where bookmark.kind == .image: asset.assetId
        default: nil
        }
    }

    /// A text bookmark with no title of its own would only repeat the card below.
    private var showsTitle: Bool {
        if case .text = bookmark.content { return bookmark.title?.nonBlank != nil }
        return true
    }

    private var kindLine: some View {
        let kind = bookmark.kind
        let isPaper = paperID != nil
        let words = isPaper ? "Paper · arXiv" : [kind.label, bookmark.domain].compactMap { $0 }.joined(separator: " · ")
        return Text("\(Image(systemName: isPaper ? "text.document" : kind.systemImage)) \(words)")
            .font(.kk.kicker)
            .textCase(.uppercase)
            .tracking(0.88)
            .foregroundStyle(Color.kk.inkMuted)
            .accessibilityLabel(words)
    }

    private var paperID: ArxivID? { bookmark.arxivID ?? paper?.id }

    @ViewBuilder private var keys: some View {
        if let paperID {
            FlowLayout(spacing: Metrics.space3) {
                OpenKey(title: "Open on arXiv", url: paperID.abstractURL)
                OpenKey(title: "Open HTML", systemImage: "doc.plaintext", url: paperID.htmlURL, prominent: false)
                CopyKey(title: "Copy link", text: paperID.abstractURL.absoluteString)
            }
        } else {
            savedKeys
        }
    }

    @ViewBuilder private var savedKeys: some View {
        switch bookmark.content {
        case .link(let link):
            FlowLayout(spacing: Metrics.space3) {
                if ["http", "https"].contains(link.url.scheme?.lowercased()) {
                    OpenKey(url: link.url)
                }
                CopyKey(title: "Copy link", text: link.url.absoluteString)
            }
        case .text(let text):
            CopyKey(title: "Copy text", text: text.text)
        case .asset, .unknown:
            EmptyView()
        }
    }
}

private struct OpenKey: View {
    @Environment(\.openURL) private var openURL
    var title = "Open original"
    var systemImage = "safari"
    let url: URL
    var prominent = true

    var body: some View {
        Button(title, systemImage: systemImage) { openURL(url) }
            .buttonStyle(KeyButtonStyle(prominent: prominent))
    }
}

/// Copies, then says so for a second and a half.
private struct CopyKey: View {
    let title: String
    let text: String
    @State private var copies = 0
    @State private var copied = false

    var body: some View {
        Button(copied ? "Copied" : title, systemImage: "doc.on.doc") {
            #if os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            #else
            UIPasteboard.general.string = text
            #endif
            copied = true
            copies += 1
        }
        .buttonStyle(KeyButtonStyle())
        .task(id: copies) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            copied = false
        }
    }
}

#Preview("Detail, light") { DetailPreview(id: PreviewBookmarks.everything.id) }
#Preview("Detail, dark") { DetailPreview(id: PreviewBookmarks.everything.id).preferredColorScheme(.dark) }
#Preview("Detail, note") { DetailPreview(id: PreviewBookmarks.note.id) }
#Preview("Detail, PDF") { DetailPreview(id: PreviewBookmarks.pdf.id) }
#Preview("Detail, link") { DetailPreview(id: PreviewBookmarks.link.id) }
#Preview("Detail, nothing chosen") {
    Loaded { DetailView(library: $0) }.frame(width: 560, height: 400)
}

private struct DetailPreview: View {
    let id: Bookmark.ID

    var body: some View {
        Loaded { library in
            DetailView(library: library)
                .onChange(of: library.phase) { library.selectedBookmarkID = id }
        }
        .frame(width: 640, height: 800)
    }
}
