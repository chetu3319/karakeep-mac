import KarakeepKit

/// The readers of one window. One with something unsaved outlives its view, so typed text is never lost.
@MainActor
final class ReaderShelf {
    private(set) var readers: [PDFFile: PDFReader] = [:]
    private(set) var webReaders: [WebLink: WebReader] = [:]

    func reader(for file: PDFFile, library: Library) -> PDFReader {
        if let reader = readers[file] { return reader }
        let reader = PDFReader(file: file, library: library)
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
}
