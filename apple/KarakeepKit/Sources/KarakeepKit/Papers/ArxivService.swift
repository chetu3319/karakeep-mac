import Foundation
import PDFKit

/// A paper's file, and which paper and version its first page says it is.
public struct ArxivPDF: Sendable, Equatable {
    public let id: ArxivID
    public let data: Data

    public init(id: ArxivID, data: Data) {
        self.id = id
        self.data = data
    }

    public var fileName: String { "arXiv \(id.name.replacing("/", with: "_")).pdf" }

    /// The paper stamped on the first page of a file.
    @concurrent static func stamp(in data: Data) async -> ArxivID? {
        PDFDocument(data: data)?.page(at: 0)?.string.flatMap(ArxivID.init(stampIn:))
    }
}

/// arXiv, as far as this app needs it. It is never given the API key.
public protocol ArxivProviding: Sendable {
    /// Nil if arXiv has no such paper.
    func paper(_ id: ArxivID) async throws(KarakeepError) -> ArxivPaper?
    func pdf(_ id: ArxivID) async throws(KarakeepError) -> ArxivPDF
    /// The file is kept elsewhere now.
    func dropPDF(_ id: ArxivID) async
}

/// Asks arXiv once and keeps the answers on disk. Its rules for the API are one request at a time, three seconds apart.
public actor ArxivService: ArxivProviding {
    private struct Entry: Codable {
        var savedAt: Date
        /// Nil if there is no such paper.
        var paper: ArxivPaper?
    }

    private static let pdfLimit = 200 * 1024 * 1024
    private static let lifetime: TimeInterval = 30 * 24 * 3600

    private let session: URLSession
    private let directory: URL
    private let spacing: Duration
    private let now: @Sendable () -> Date
    private var last: Task<Data, any Error>?

    public init(session: URLSession = URLSession(configuration: .ephemeral),
                directory: URL = .cachesDirectory.appending(path: "ArxivPapers", directoryHint: .isDirectory),
                spacing: Duration = .seconds(3), now: @escaping @Sendable () -> Date = { .now }) {
        self.session = session
        self.directory = directory
        self.spacing = spacing
        self.now = now
    }

    public func paper(_ id: ArxivID) async throws(KarakeepError) -> ArxivPaper? {
        let file = directory.appending(path: Self.fileName(id.name) + ".plist")
        if let data = try? Data(contentsOf: file), let entry = try? PropertyListDecoder().decode(Entry.self, from: data),
           now().timeIntervalSince(entry.savedAt) < Self.lifetime {
            return entry.paper
        }
        let reply: Data
        do {
            reply = try await inTurn(ArxivPaper.request(for: id))
        } catch {
            throw .paperUnavailable
        }
        let paper = ArxivPaper(atom: reply)
        // Another paper's details would be worse than none.
        guard paper == nil || paper?.id.number == id.number else { throw .paperUnavailable }
        // No paper in it: either there is none, or this isn't the API's answer.
        if paper == nil, !String(decoding: reply.prefix(1000), as: UTF8.self).contains("<feed") { throw .paperUnavailable }
        if let data = try? PropertyListEncoder().encode(Entry(savedAt: now(), paper: paper)) { write(data, to: file) }
        return paper
    }

    /// One request to the API, after the one before it and a pause.
    private func inTurn(_ url: URL) async throws -> Data {
        let task = Task { [last, session, spacing] in
            if let last {
                _ = await last.result
                try await Task.sleep(for: spacing)
            }
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return data
        }
        last = task
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    public func pdf(_ id: ArxivID) async throws(KarakeepError) -> ArxivPDF {
        // Without a version, the one fetched before stands, so that pages don't move under the highlights.
        if let kept = kept(id), let data = try? Data(contentsOf: kept.file) { return ArxivPDF(id: kept.id, data: data) }
        let guardian = SizeLimit(Self.pdfLimit)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: URLRequest(url: id.pdfURL, timeoutInterval: 60), delegate: guardian)
        } catch {
            throw guardian.exceeded ? .tooLarge : .paperUnavailable
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.starts(with: Data("%PDF".utf8)) else {
            throw .paperUnavailable
        }
        let stamp = await ArxivPDF.stamp(in: data)
        let pdf = ArxivPDF(id: stamp?.number == id.number ? stamp ?? id : id, data: data)
        write(data, to: directory.appending(path: Self.fileName(pdf.id.name) + ".pdf"))
        return pdf
    }

    public func dropPDF(_ id: ArxivID) {
        if let kept = kept(id) { try? FileManager.default.removeItem(at: kept.file) }
    }

    // MARK: Disk

    private func kept(_ id: ArxivID) -> (id: ArxivID, file: URL)? {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files.sorted(by: { $0.path < $1.path }) where file.pathExtension == "pdf" {
            let name = file.deletingPathExtension().lastPathComponent.replacing("_", with: "/")
            if let found = ArxivID(name), found == id || (id.version == nil && found.number == id.number) { return (found, file) }
        }
        return nil
    }

    private static func fileName(_ name: String) -> String { name.replacing("/", with: "_") }

    private func write(_ data: Data, to file: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
