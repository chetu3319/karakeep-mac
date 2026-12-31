import KarakeepKit

/// The readers of one window. One with something unsaved outlives its view, so typed text is never lost.
@MainActor
final class ReaderShelf {
    private(set) var readers: [PDFFile: PDFReader] = [:]
    private(set) var webReaders: [WebLink: WebReader] = [:]

    func reader(for file: PDFFile, library: Library) -> PDFReader {
        if let reader = readers[file] { return reader }
        let reader = PDFReader(file: file, library: library, sharingLines: Explaining.sharedLines(of: library))
        readers[file] = reader
        return reader
    }

    func reader(for link: WebLink, library: Library) -> WebReader {
        if let reader = webReaders[link] { return reader }
        let reader = WebReader(link: link, library: library)
        webReaders[link] = reader
        return reader
    }

    func leave(_ reader: PDFReader) {
        reader.close()
        if !reader.hasUnsaved { readers[reader.file] = nil }
    }

    func leave(_ reader: WebReader) {
        reader.close()
        if !reader.hasUnsaved { webReaders[reader.link] = nil }
    }

    // MARK: On Details

    /// For bookmarks whose page or file isn't open.
    private(set) var keepers: [Bookmark.ID: HighlightKeeper] = [:]

    /// The open page's own, so that a change on either shows on both. One with something unsaved comes first.
    func keeper(for id: Bookmark.ID, library: Library) -> HighlightKeeper {
        if let keeper = keepers[id] { return keeper }
        if let reader = reader(on: id) { return reader }
        let keeper = HighlightKeeper(bookmarkID: id, library: library)
        keepers[id] = keeper
        return keeper
    }

    private func reader(on id: Bookmark.ID) -> HighlightKeeper? {
        readers.values.first { $0.bookmarkID == id } ?? webReaders.values.first { $0.bookmarkID == id }
    }

    func leaveDetails(_ keeper: HighlightKeeper) {
        let id = keeper.bookmarkID
        guard reader(on: id) !== keeper else { return }
        // Later, as a note left open is only handed over as its field goes too.
        Task {
            while keeper.isSaving { try? await Task.sleep(for: .milliseconds(50)) }
            if !keeper.hasUnsaved, keepers[id] === keeper { keepers[id] = nil }
            // The page may have been opened meanwhile, and have asked too early.
            reader(on: id)?.loadHighlights()
        }
    }
}
