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
        .onAppear {
            let reader = shelf.reader(for: file, library: library)
            self.reader = reader
            reader.load()
        }
        .onChange(of: isActive) { if !$1 { reader?.closeNote(save: true) } }
        .onDisappear {
            if let reader { shelf.leave(reader) }
            reader = nil
        }
    }
}

/// What the reader shows: the pages and what floats over them, or why there are none.
struct PDFReaderView: View {
    let reader: PDFReader
    var isActive = true
    var notesBeside = Binding.constant(false)
    var originalColors = Binding.constant(false)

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
                PDFSurface(reader: reader, document: document, marks: reader.marks,
                           selectionsUsed: reader.selectionsUsed, openID: reader.openID, isActive: isActive, notesBeside: notesBeside,
                           originalColors: originalColors)
                    .overlay { SelectionOverlay(reader: reader, topInset: pane.safeAreaInsets.top) }
                    // Under the window's toolbar, as the web page is.
                    .ignoresSafeArea()
            }
            HighlightStrip(reader: reader)
        }
        #else
        PDFSurface(document: document, isActive: isActive)
            // Under the toolbar, as the web page is.
            .ignoresSafeArea(.container, edges: .vertical)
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
    let selectionsUsed: Int
    let openID: PDFReader.Mark.ID?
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
        view.follow(selectionsUsed: selectionsUsed)
    }
}
#else
/// PDFKit's own viewer. Highlights are drawn in it in a later part.
private struct PDFSurface: UIViewRepresentable {
    let document: PDFDocument
    let isActive: Bool

    func makeUIView(context: Context) -> PDFView {
        let view = TopKeepingPDFView()
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = UIColor(Color.kk.paperSunk)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        view.isHidden = !isActive
        guard view.document !== document else { return }
        view.document = document
        // After the document, so that it is fitted to the width.
        view.autoScales = true
    }
}

/// Fits its pages anew when the pane's width changes, as when the sidebar goes. PDFKit then leaves the top of the first page under
/// the toolbar, so one that was at its top is put back there.
private final class TopKeepingPDFView: PDFView {
    private var settling: Task<Void, Never>?

    override var frame: CGRect {
        get { super.frame }
        set { resize(to: newValue.width) { super.frame = newValue } }
    }

    override var bounds: CGRect {
        get { super.bounds }
        set { resize(to: newValue.width) { super.bounds = newValue } }
    }

    private func resize(to width: CGFloat, _ change: () -> Void) {
        guard width != super.bounds.width, let scroller = subviews.lazy.compactMap({ $0 as? UIScrollView }).first else {
            return change()
        }
        let wasAtTop = settling != nil || scroller.contentOffset.y <= 1 - scroller.adjustedContentInset.top
        change()
        guard wasAtTop else { return }
        // PDFKit moves the page a little after this, and the width may still be changing.
        settling?.cancel()
        settling = Task { [weak self, weak scroller] in
            do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
            if let scroller { scroller.contentOffset.y = -scroller.adjustedContentInset.top }
            self?.settling = nil
        }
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
