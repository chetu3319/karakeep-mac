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
    #if os(iOS)
    /// Whether `ReadingControls` are over the bar, in place of a picker in it.
    var hasControlsOver = false
    #else
    /// The page or file has the whole window.
    var isExpanded = Binding.constant(false)
    #endif
    var addBookmark: () -> Void = {}
    @State private var images = ImageCache()
    @State private var fills = LinkFills()
    @AppStorage(DetailTab.storageKey) private var tab = DetailTab.details
    /// What is loaded, on screen or behind Details.
    @State private var opened: Reading?
    @State private var shelf = ReaderShelf()
    @Environment(PageOnScreen.self) private var onScreen: PageOnScreen?

    var body: some View {
        Group {
            if let bookmark = library.selectedBookmark {
                let reading = Reading(bookmark)
                let shows = tab == .web && reading != nil
                ZStack {
                    if let reading, shows || opened == reading {
                        Group {
                            switch reading {
                            case .web(let link):
                                WebTab(link: link, library: library, shelf: shelf, isActive: shows)
                                    .id(link)
                            case .pdf(let file):
                                PDFTab(file: file, library: library, shelf: shelf, isActive: shows)
                                    .id(file)
                            }
                        }
                        .padding(.leading, EdgeInsets.page.leading)
                        .padding(.trailing, EdgeInsets.page.trailing)
                    }
                    if !shows {
                        ScrollViewReader { scroll in
                            ScrollView {
                                DetailColumn(bookmark: bookmark, library: library, images: images, fills: fills, shelf: shelf)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentMargins(.trailing, EdgeInsets.page.trailing, for: .scrollIndicators)
                            .environment(\.detailScroll, scroll)
                        }
                        // A new bookmark is a new column: it starts at the top, with nothing carried over.
                        .id(bookmark.id)
                    }
                }
                // Whichever tab shows, as this also saves a paper's details.
                .task(id: bookmark.id) { await library.papers.look(up: bookmark) }
                // Once opened, the page or file is kept for as long as its bookmark is chosen.
                .onChange(of: shows ? reading : nil, initial: true) { if let new = $1 { opened = new } }
                .onChange(of: reading) { if opened != $1 { opened = nil } }
                // A highlight chosen in the list of all of them is on the page, not on Details.
                .onChange(of: library.jump, initial: true) { if $1?.bookmarkID == bookmark.id, reading != nil { tab = .web } }
            } else {
                NothingChosen(addBookmark: addBookmark)
            }
        }
        #if os(macOS)
        .pageOnGround()
        #else
        .pageOnGround(hasHead: hasControlsOver)
        #endif
        .toolbar {
            #if os(iOS)
            if let reading = library.selectedBookmark.flatMap(Reading.init), !hasControlsOver {
                // With a button for the contents too, there would be no room for the picker.
                if tab == .web { ToolbarItem(placement: .primaryAction) { ReadingMenu(reading: reading, library: library, hasContents: true) } }
                ToolbarItem(placement: .primaryAction) { DetailTabPicker(tab: $tab, reading: reading) }
                    // The picker has a container of its own, and the toolbar's would show round it.
                    .sharedBackgroundVisibility(.hidden)
            } else {
                // Keeps the bar.
                ToolbarItem(placement: .primaryAction) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
                    .sharedBackgroundVisibility(.hidden)
            }
            #else
            // Always over this pane. The principal place is the middle of the window, which can be over the list.
            if let reading = library.selectedBookmark.flatMap(Reading.init) {
                // At the window's end, beside the search field, where they stay while the panes open and close (`PaneFolder`).
                ToolbarSpacer(.flexible, placement: .primaryAction)
                if tab == .web, let contents = onScreen?.contents {
                    ToolbarItem(placement: .primaryAction) { ContentsButton(contents: contents) }
                }
                if tab == .web || isExpanded.wrappedValue {
                    ToolbarItem(placement: .primaryAction) { ExpandButton(isExpanded: isExpanded) }
                }
                ToolbarItem(placement: .primaryAction) { DetailTabPicker(tab: $tab, reading: reading) }
            } else {
                // With nothing here, the list's button would move over this pane.
                ToolbarItem(placement: .primaryAction) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
                    .sharedBackgroundVisibility(.hidden)
            }
            #endif
        }
    }
}

#if os(iOS)
/// Details/Web and the expand button, fixed to the page's corner. In the pane's bar they would be carried along, off the edge and
/// back, whenever the pane slides or widens. Like the sidebar's, they lie bare on their panel, in line with every bar's buttons.
struct ReadingControls: View {
    let library: Library
    @Binding var isExpanded: Bool
    @AppStorage(DetailTab.storageKey) private var tab = DetailTab.details
    @Environment(PageOnScreen.self) private var onScreen: PageOnScreen?

    var body: some View {
        if let reading = library.selectedBookmark.flatMap(Reading.init) {
            HStack(spacing: Metrics.space2) {
                Group {
                    if tab == .web, let contents = onScreen?.contents { ContentsButton(contents: contents) }
                    if tab == .web { ReadingMenu(reading: reading, library: library) }
                    // For the page or file. Once expanded it stays beside Details as well, as the way back.
                    if tab == .web || isExpanded { ExpandButton(isExpanded: $isExpanded) }
                }
                .buttonStyle(BareBarButton())
                DetailTabPicker(tab: $tab, reading: reading)
            }
            // As tall as a system bar's buttons, so all are centred on one line.
            .frame(height: BareBarButton.side)
            .padding(.trailing, EdgeInsets.page.trailing + Metrics.space3)
        }
    }
}

/// A bar's symbol without the glass.
private struct BareBarButton: ButtonStyle {
    static let side: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 19))
            .foregroundStyle(Color.kk.ink)
            .opacity(configuration.isPressed ? 0.4 : 1)
            .frame(width: Self.side, height: Self.side)
            .contentShape(.rect)
            .hoverEffect(.highlight)
    }
}

/// What the Mac has in a page's right-click menu and in its menu bar.
private struct ReadingMenu: View {
    let reading: Reading
    let library: Library
    /// Where they have no button of their own.
    var hasContents = false
    @Environment(PageOnScreen.self) private var onScreen: PageOnScreen?
    private var page: BrowserPage? { onScreen?.page }
    @AppStorage(NotesBeside.key) private var notesBeside = false
    @AppStorage(OriginalPageColors.key) private var originalColors = false

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            switch reading {
            case .web:
                Button("Back", systemImage: "chevron.backward") { page?.goBack() }
                    .disabled(page?.canGoBackOrDismiss != true)
                Button("Forward", systemImage: "chevron.forward") { page?.goForward() }
                    .disabled(page?.canGoForward != true)
                Button("Reload Page", systemImage: "arrow.clockwise") { page?.reload() }
                    .disabled(page == nil)
            case .pdf:
                if hasContents, let contents = onScreen?.contents {
                    Button("Contents", systemImage: "list.bullet.indent") { contents.open() }
                }
                Toggle(NotesBeside.title, isOn: $notesBeside)
                Toggle(OriginalPageColors.title, isOn: $originalColors)
            }
            if let bookmark = library.selectedBookmark {
                Divider()
                MarkButtons(bookmark: bookmark, library: library)
            }
        }
        .modifier(ContentsAnchor(contents: hasContents ? onScreen?.contents : nil))
    }
}
#endif

private struct ExpandButton: View {
    @Binding var isExpanded: Bool

    var body: some View {
        Button(isExpanded ? "Show bookmarks" : "Expand",
               systemImage: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
            isExpanded.toggle()
        }
        .help(isExpanded ? "Show the bookmarks again (⌃⌘E)" : "Give the page the whole window (⌃⌘E)")
    }
}

extension FocusedValues {
    /// Set while a bookmark with something to read is chosen.
    @Entry var isExpanded: Binding<Bool>?
}

/// The expand button in the View menu.
struct ExpandCommands: Commands {
    @FocusedValue(\.isExpanded) private var isExpanded

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button(isExpanded?.wrappedValue == true ? "Show Bookmarks" : "Expand Page") { isExpanded?.wrappedValue.toggle() }
                .keyboardShortcut("e", modifiers: [.control, .command])
                .disabled(isExpanded == nil)
            Divider()
        }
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

/// The page before a bookmark is chosen.
private struct NothingChosen: View {
    let addBookmark: () -> Void

    var body: some View {
        VStack(spacing: Metrics.space4) {
            DotGrille()
                .padding(.bottom, Metrics.space2)
            Text("Select a bookmark")
                .font(.kk.body)
                .foregroundStyle(Color.kk.inkMuted)
            Button("Add a bookmark", systemImage: "plus", action: addBookmark)
                .buttonStyle(KeyButtonStyle())
        }
        .padding(Metrics.space4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The round loudspeaker of a T3 radio.
private struct DotGrille: View {
    private static let across = 9

    var body: some View {
        Canvas { context, size in
            let middle = CGFloat(Self.across - 1) / 2
            for row in 0..<Self.across {
                for column in 0..<Self.across {
                    let (x, y) = (CGFloat(column) - middle, CGFloat(row) - middle)
                    guard hypot(x, y) <= middle + 0.3 else { continue }
                    let centre = CGPoint(x: size.width / 2 + x * Metrics.space4, y: size.height / 2 + y * Metrics.space4)
                    context.fill(Path(ellipseIn: CGRect(x: centre.x - 2, y: centre.y - 2, width: 4, height: 4)), with: .color(.kk.inkMuted))
                }
            }
        }
        .frame(width: CGFloat(Self.across) * Metrics.space4, height: CGFloat(Self.across) * Metrics.space4)
        .accessibilityHidden(true)
    }
}

/// Source, title, author, keys, then what `DetailDesign` chose and the sections; each only if the bookmark has it.
struct DetailColumn: View {
    #if os(macOS)
    private static let top: CGFloat = 2
    #else
    private static let top = Metrics.space2
    #endif
    let bookmark: Bookmark
    let library: Library
    let images: ImageCache
    let fills: LinkFills
    let shelf: ReaderShelf
    @State private var pictureFailed = false
    @State private var found: LinkFill?
    /// The words of a note.
    @State private var isEditing = false
    @State private var highlights: HighlightKeeper?

    init(bookmark: Bookmark, library: Library, images: ImageCache, fills: LinkFills = LinkFills(), shelf: ReaderShelf = ReaderShelf(),
         isEditing: Bool = false) {
        self.bookmark = bookmark
        self.library = library
        self.images = images
        self.fills = fills
        self.shelf = shelf
        _isEditing = State(initialValue: isEditing)
    }

    var body: some View {
        let design = DetailDesign(bookmark, paper: paper)
        VStack(alignment: .leading, spacing: Metrics.space6) {
            VStack(alignment: .leading, spacing: Metrics.space3) {
                SourceLine(bookmark: bookmark, design: design, icon: icon(in: design), date: date(in: design))
                if let title = title(in: design) {
                    Text(title)
                        .font(.kk.readingTitle)
                        .foregroundStyle(Color.kk.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                if let author = author(in: design) {
                    Text("By \(author)")
                        .font(.kk.reading.italic())
                        .foregroundStyle(Color.kk.inkMuted)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            keys(for: design)
            content(for: design)
            // The abstract is on the sheet; saved as the summary for other devices, it would only be there twice.
            DetailSections(bookmark: bookmark, library: library, showsSummary: paper == nil || bookmark.summary != paper?.asSummary,
                           highlights: highlights)
        }
        .frame(maxWidth: 680, alignment: .leading)
        .padding([.horizontal, .bottom], Metrics.space8)
        // Level with the first lines of the other columns.
        .padding(.top, Self.top)
        .fillsGaps(of: bookmark, into: $found, remembering: fills)
        .onAppear {
            guard Reading(bookmark) != nil else { return }
            let keeper = shelf.keeper(for: bookmark.id, library: library)
            highlights = keeper
            keeper.loadHighlights()
        }
        .onDisappear { if let highlights { shelf.leaveDetails(highlights) } }
        // One the server refused is open again.
        .onChange(of: library.unsavedText(of: bookmark.id), initial: true) { if $1 != nil { isEditing = true } }
    }

    @ViewBuilder private func content(for design: DetailDesign) -> some View {
        switch design {
        case .paper where paper != nil:
            PaperSheet(paper: paper!, bookmark: bookmark, isUnsaved: library.papers.unsaved.contains(bookmark.id))
        case .general, .paper:
            if bookmark.kind == .image { picture(maxHeight: 640) }
            if isEditing {
                NoteCardEditor(bookmark: bookmark, library: library, isEditing: $isEditing)
            } else {
                BookmarkObject(bookmark: bookmark, hasPicture: hasPicture) { picture() }
            }
        case .video(let video):
            VideoStage(video: video) { poster }
            BookmarkObject(bookmark: bookmark) {}
        case .post(let post):
            if case .link(let link) = bookmark.content {
                PostCard(bookmark: bookmark, link: link, post: post, fill: fill) { picture(maxHeight: 760) }
            }
        }
    }

    // MARK: Pictures

    private var hasPicture: Bool { pictureID != nil ? !pictureFailed : fill?.picture != nil }

    /// The saved picture, or the one the page gave.
    @ViewBuilder private func picture(maxHeight: CGFloat = 360) -> some View {
        if let id = pictureID {
            if !pictureFailed {
                AssetImage(id: id, library: library, images: images, maxHeight: maxHeight) { pictureFailed = true }
            }
        } else if let picture = fill?.picture {
            PictureFrame(image: picture, maxHeight: maxHeight)
        }
    }

    /// Fills the frame: YouTube's older pictures have black bars above and below, which this puts out of sight.
    @ViewBuilder private var poster: some View {
        if let id = pictureID {
            if !pictureFailed {
                AssetPicture(id: id, library: library, images: images, onFailure: { pictureFailed = true }) { image in
                    if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() }
                }
            }
        } else if let picture = fill?.picture {
            Image(decorative: picture, scale: 1).resizable().scaledToFill()
        }
    }

    private var pictureID: String? { bookmark.pictureAssetID }

    // MARK: Words

    /// What arXiv says of it, once that is known.
    private var paper: ArxivPaper? { library.papers.known[bookmark.id] }

    /// What the page itself gave for the parts Karakeep has not saved.
    private var fill: LinkFill? { found?.bookmark == bookmark ? found : fills[bookmark] }

    private var link: LinkContent? {
        guard case .link(let link) = bookmark.content else { return nil }
        return link
    }

    private func icon(in design: DetailDesign) -> CGImage? {
        // The page of a post may give its author's photo for an icon. The card has that.
        if case .post = design, link?.favicon == nil, fill?.avatar != nil { return nil }
        return fill?.icon
    }

    private func title(in design: DetailDesign) -> String? {
        // The reader's own title, or arXiv's in place of a file name or "[1706.03762] …".
        if let paper { return BookmarkChange(filling: bookmark, from: paper).title ?? bookmark.displayTitle }
        // A text or a post with no title of the reader's own would only repeat the card below.
        // While it is written, its title is on the card too.
        if case .text = bookmark.content { return isEditing ? nil : bookmark.title?.nonBlank }
        if case .post = design { return bookmark.title?.nonBlank }
        return bookmark.displayTitle(filledFrom: fill?.details)
    }

    private func author(in design: DetailDesign) -> String? {
        // Papers and posts name theirs on the card.
        switch design {
        case .paper, .post: nil
        case .general, .video: link?.author?.nonBlank ?? fill?.details.author
        }
    }

    private func date(in design: DetailDesign) -> Date? {
        // A paper's is on its sheet.
        if case .paper = design { return nil }
        return link?.datePublished ?? fill?.details.post?.date
    }

    // MARK: Keys

    private func keys(for design: DetailDesign) -> some View {
        FlowLayout(spacing: Metrics.space3) {
            linkKeys(for: design)
            MarkKeys(bookmark: bookmark, library: library)
        }
    }

    @ViewBuilder private func linkKeys(for design: DetailDesign) -> some View {
        switch (design, bookmark.content) {
        case (.paper(let id), _):
            OpenKey(title: "Open on arXiv", url: id.abstractURL)
            OpenKey(title: "Open HTML", systemImage: "doc.plaintext", url: id.htmlURL, prominent: false)
            CopyKey(title: "Copy link", text: id.abstractURL.absoluteString)
        case (_, .link(let link)):
            if LinkPolicy.isWeb(link.url) {
                switch design {
                // The play key is the one to press.
                case .video(let video): OpenKey(title: "Open on \(video.site.rawValue)", url: link.url, prominent: false)
                case .post(let post): OpenKey(title: "Open on \(post.site.rawValue)", url: link.url)
                default: OpenKey(url: link.url)
                }
            }
            CopyKey(title: "Copy link", text: link.url.absoluteString)
        case (_, .text(let text)):
            Button("Edit", systemImage: "pencil") { isEditing = true }
                .buttonStyle(KeyButtonStyle())
                .disabled(isEditing)
            CopyKey(title: "Copy text", text: text.text)
        case (_, .asset), (_, .unknown):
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
#Preview("Detail, video") { DetailPreview(id: PreviewBookmarks.video.id) }
#Preview("Detail, post") { DetailPreview(id: PreviewBookmarks.post.id) }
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
