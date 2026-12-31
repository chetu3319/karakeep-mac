import KarakeepKit
import PDFKit
import SwiftUI

/// The PDF of a bookmark, filling the pane. The file is first fetched when this appears and let go when it goes. Details may
/// cover it in between (`isActive` false).
struct PDFTab: View {
    let file: PDFFile
    let library: Library
    let shelf: ReaderShelf
    let isActive: Bool
    @State private var reader: PDFReader?
    @Environment(PageOnScreen.self) private var onScreen: PageOnScreen?
    @AppStorage(NotesBeside.key) private var notesBeside = false
    @AppStorage(OriginalPageColors.key) private var originalColors = false

    var body: some View {
        ZStack {
            Color.clear
            if let reader { PDFReaderView(reader: reader, isActive: isActive, notesBeside: $notesBeside,
                              originalColors: $originalColors) }
        }
        .opacity(isActive ? 1 : 0)
        .allowsHitTesting(isActive)
        .accessibilityHidden(!isActive)
        .focusedSceneValue(\.highlightActions, isActive ? reader.map(HighlightActions.init) : nil)
        .onChange(of: isActive ? reader.map(ObjectIdentifier.init) : nil, initial: true) { old, new in
            if new != nil { onScreen?.reader = reader } else if old != nil { leaveScreen() }
        }
        .onAppear {
            let reader = shelf.reader(for: file, library: library)
            self.reader = reader
            reader.load()
            reader.takeJump()
        }
        .onChange(of: library.jump) { reader?.takeJump() }
        .onChange(of: isActive) { if !$1 { reader?.closeNote(save: true) } }
        .onDisappear {
            leaveScreen()
            if let reader { shelf.leave(reader) }
            reader = nil
        }
    }

    /// The next one's may be there already.
    private func leaveScreen() {
        if onScreen?.reader === reader { onScreen?.reader = nil }
    }
}

/// What the reader shows: the pages and what floats over them, or why there are none.
struct PDFReaderView: View {
    let reader: PDFReader
    var isActive = true
    var notesBeside = Binding.constant(false)
    var originalColors = Binding.constant(false)
    #if os(iOS)
    @State private var place = NotePlace()
    #endif

    var body: some View {
        switch reader.phase {
        case .idle, .loading:
            ProgressView("Loading PDF…")
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            if let document = reader.document { pages(document) }
        case .locked:
            PDFProblem(title: "This PDF is locked", message: "A password is needed to open it.")
        case .unreadable:
            PDFProblem(title: "Couldn't read this PDF", message: "The file may be damaged.") { reader.load() }
        case .failed(.tooLarge):
            PDFProblem(title: "This PDF is too large", message: "Files over 200 MB can't be opened here.")
        case .failed(.paperUnavailable):
            PDFProblem(title: "Couldn't get this paper", message: "arXiv can't be reached, or has no PDF of it.") { reader.load() }
        case .failed(let error):
            PDFProblem(title: "Couldn't load this PDF", message: error.message) { reader.load() }
        }
    }

    private func pages(_ document: PDFDocument) -> some View {
        #if os(macOS)
        VStack(spacing: 0) {
            GeometryReader { pane in
                PDFSurface(reader: reader, document: document, marks: reader.marks, held: reader.openCard?.spans ?? [],
                           isAI: reader.explainer.isOpen, sight: reader.sight,
                           selectionsUsed: reader.selectionsUsed, openID: reader.openID, soughtID: reader.sought?.id, isActive: isActive, notesBeside: notesBeside,
                           originalColors: originalColors)
                    .overlay { SelectionOverlay(reader: reader, topInset: pane.safeAreaInsets.top) }
                    .overlay { WordsCardOverlay(reader: reader, topInset: pane.safeAreaInsets.top) }
                    // Under the window's toolbar, as the web page is.
                    .ignoresSafeArea()
                    .overlay(alignment: .bottom) { WayBackKey(reader: reader) }
            }
            HighlightStrip(reader: reader)
        }
        #else
        ZStack {
            VStack(spacing: 0) {
                PDFSurface(reader: reader, place: place, document: document, marks: reader.marks, held: reader.openCard?.spans ?? [],
                           isAI: reader.explainer.isOpen,
                           sight: reader.sight,
                           selectionsUsed: reader.selectionsUsed, openID: reader.openID, soughtID: reader.sought?.id, isActive: isActive,
                           notesBeside: notesBeside.wrappedValue, originalColors: originalColors.wrappedValue)
                    // Under the toolbar, as the web page is.
                    .ignoresSafeArea(.container, edges: .vertical)
                    // The pages take their new width before the pane has slid to it. This is what then shows past their edge.
                    .background(alignment: .leading) {
                        Color.kk.paperSunk.frame(width: 2000).ignoresSafeArea().opacity(isActive ? 1 : 0)
                    }
                    .overlay(alignment: .bottom) { WayBackKey(reader: reader) }
                HighlightStrip(reader: reader)
            }
            .ignoresSafeArea(.keyboard)
            TouchNote(reader: reader, place: place)
            GeometryReader { pane in
                WordsCardOverlay(reader: reader, topInset: pane.safeAreaInsets.top)
                    // The page ends before the window does, and cuts what goes past it.
                    .padding(.bottom, EdgeInsets.page.bottom)
                    .ignoresSafeArea(.container, edges: .vertical)
            }
        }
        #endif
    }
}

private struct PDFProblem: View {
    let title: String
    let message: String
    var retry: (() -> Void)?

    init(title: String, message: String, retry: (() -> Void)? = nil) {
        self.title = title
        self.message = message
        self.retry = retry
    }

    var body: some View {
        VStack(spacing: Metrics.space3) {
            Text(title)
                .font(.kk.title)
                .foregroundStyle(Color.kk.ink)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.kk.body)
                .foregroundStyle(Color.kk.inkMuted)
            if let retry {
                Button("Try again", action: retry)
                    .buttonStyle(KeyButtonStyle(prominent: true))
            }
        }
        .multilineTextAlignment(.center)
        .padding(Metrics.space8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if os(macOS)
private struct PDFSurface: NSViewRepresentable {
    let reader: PDFReader
    let document: PDFDocument
    // Passed in so that a change to any of them updates the view.
    let marks: [PDFReader.Mark]
    let held: [PageSpan]
    let isAI: Bool
    let sight: PDFReader.Sight?
    let selectionsUsed: Int
    let openID: PDFReader.Mark.ID?
    let soughtID: PDFReader.Mark.ID?
    let isActive: Bool
    @Binding var notesBeside: Bool
    @Binding var originalColors: Bool

    func makeNSView(context: Context) -> MarkedPDFView { MarkedPDFView(reader: reader) }

    func updateNSView(_ view: MarkedPDFView, context: Context) {
        // Behind Details it takes no clicks and sets no cursor.
        view.isHidden = !isActive
        view.setNotesBeside = { notesBeside = $0 }
        view.notesBeside = notesBeside
        view.setOriginalColors = { originalColors = $0 }
        view.originalColors = originalColors
        view.show(document)
        view.update(marks)
        view.hold(held, isAI: isAI)
        view.look(at: sight)
        view.follow(selectionsUsed: selectionsUsed)
    }
}
#else
private struct PDFSurface: UIViewRepresentable {
    let reader: PDFReader
    let place: NotePlace
    let document: PDFDocument
    // Passed in so that a change to any of them updates the view.
    let marks: [PDFReader.Mark]
    let held: [PageSpan]
    let isAI: Bool
    let sight: PDFReader.Sight?
    let selectionsUsed: Int
    let openID: PDFReader.Mark.ID?
    let soughtID: PDFReader.Mark.ID?
    let isActive: Bool
    let notesBeside: Bool
    let originalColors: Bool

    func makeUIView(context: Context) -> TouchPDFView { TouchPDFView(reader: reader, place: place) }

    func updateUIView(_ view: TouchPDFView, context: Context) {
        view.isHidden = !isActive
        view.originalColors = originalColors
        view.show(document)
        view.notesBeside = notesBeside
        view.update(marks)
        view.hold(held, isAI: isAI)
        view.look(at: sight)
        view.follow(selectionsUsed: selectionsUsed)
    }
}
#endif

#Preview("PDF, light") { PDFPreview() }
#Preview("PDF, dark") { PDFPreview().preferredColorScheme(.dark) }

private struct PDFPreview: View {
    @State private var shelf = ReaderShelf()

    var body: some View {
        Loaded { library in
            PDFTab(file: PDFFile(bookmarkID: PreviewBookmarks.pdf.id, assetID: "a1"), library: library,
                   shelf: shelf, isActive: true)
        }
        .frame(width: 640, height: 800)
    }
}
