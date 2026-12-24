import Foundation
import Observation

/// What this app has already done, so that it is done once: a reader who then clears a field keeps it clear.
@MainActor
public final class PaperRecord {
    private let defaults: UserDefaults?
    private var values: [String: [String: String]] = [:]

    /// - Parameter defaults: Without one, nothing outlives this object.
    public init(defaults: UserDefaults? = nil) { self.defaults = defaults }

    private subscript(table: String) -> [String: String] {
        get { values[table] ?? defaults?.dictionary(forKey: "papers.\(table)") as? [String: String] ?? [:] }
        set {
            values[table] = newValue
            defaults?.set(newValue, forKey: "papers.\(table)")
        }
    }

    /// The bookmarks whose details, or file, have been saved in Karakeep.
    func hasSaved(_ part: Part, of id: Bookmark.ID) -> Bool { self[part.rawValue][id] != nil }
    func save(_ part: Part, of id: Bookmark.ID) { self[part.rawValue][id] = "1" }
    enum Part: String { case details, file }

    /// The paper stamped on an uploaded file: nil if it hasn't been looked at, `.some(nil)` if there is none.
    func stamp(ofAsset id: String) -> ArxivID?? { self["stamps"][id].map { ArxivID($0) } }
    func setStamp(_ stamp: ArxivID?, ofAsset id: String) { self["stamps"][id] = stamp?.name ?? "" }
}

/// The arXiv papers among the bookmarks: which they are, what arXiv says of them and their files. What Karakeep lacks of
/// these is saved there, so that other devices have it too.
@Observable @MainActor
public final class Papers {
    /// The papers looked up so far, by bookmark.
    public private(set) var known: [Bookmark.ID: ArxivPaper] = [:]
    /// The bookmarks whose details or file could not be saved. It is tried again the next time they are opened.
    public private(set) var unsaved: Set<Bookmark.ID> = []

    /// Told of every bookmark this has changed on the server.
    @ObservationIgnored var changed: (Bookmark) -> Void = { _ in }

    /// An uploaded file larger than this is not fetched just to see if it is a paper.
    private static let stampLimit = 50 * 1024 * 1024

    private let client: any KarakeepAPI
    private let arxiv: (any ArxivProviding)?
    private let record: PaperRecord
    @ObservationIgnored private var saving: Set<Bookmark.ID> = []
    @ObservationIgnored private var attaching: Set<Bookmark.ID> = []
    /// Files uploaded but not yet attached.
    @ObservationIgnored private var uploads: [Bookmark.ID: String] = [:]
    /// Too large for the server. It may be told to take more, so this is not kept.
    @ObservationIgnored private var refused: Set<Bookmark.ID> = []

    init(client: any KarakeepAPI, arxiv: (any ArxivProviding)?, record: PaperRecord) {
        self.client = client
        self.arxiv = arxiv
        self.record = record
    }

    // MARK: Details

    /// Looks up the paper a bookmark is, if it is one, and saves what Karakeep lacks. Cancelling stops the looking up only.
    public func look(up bookmark: Bookmark) async {
        guard let arxiv else { return }
        if known[bookmark.id] == nil {
            // Passing over a bookmark on the way to another asks nothing.
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil, let id = await identify(bookmark),
                  let paper = try? await arxiv.paper(id), !Task.isCancelled else { return }
            known[bookmark.id] = paper
        }
        if let paper = known[bookmark.id] { Task { await save(paper, to: bookmark.id) } }
    }

    private func identify(_ bookmark: Bookmark) async -> ArxivID? {
        if let id = bookmark.arxivID { return id }
        guard case .asset(let asset) = bookmark.content, bookmark.kind == .pdf else { return nil }
        if let stamp = record.stamp(ofAsset: asset.assetId) { return stamp }
        let size = bookmark.assets.first { $0.id == asset.assetId }?.size
        guard size ?? 0 <= Self.stampLimit, let data = try? await client.pdfData(id: asset.assetId) else { return nil }
        let stamp = await ArxivPDF.stamp(in: data)
        record.setStamp(stamp, ofAsset: asset.assetId)
        return stamp
    }

    private func save(_ paper: ArxivPaper, to id: Bookmark.ID) async {
        guard !record.hasSaved(.details, of: id), saving.insert(id).inserted else { return }
        defer { saving.remove(id) }
        do throws(KarakeepError) {
            // As it is now, not as it was when the list was loaded.
            let bookmark = try await client.bookmark(id: id)
            // The server is still reading the page, and would write over this.
            guard !bookmark.isBeingRead else { return }
            let change = BookmarkChange(filling: bookmark, from: paper)
            if !change.isEmpty {
                try await client.updateBookmark(id: id, change)
                record.save(.details, of: id)
                changed(try await client.bookmark(id: id))
            }
            record.save(.details, of: id)
            unsaved.remove(id)
        } catch {
            if !record.hasSaved(.details, of: id) { unsaved.insert(id) }
        }
    }

    // MARK: File

    /// The paper's file: the one in Karakeep, or arXiv's, which is then attached to the bookmark.
    public func pdf(_ id: ArxivID, for bookmark: Bookmark) async throws(KarakeepError) -> Data {
        if let data = try await attached(id, to: bookmark) { return data }
        guard let arxiv else { throw .paperUnavailable }
        let pdf = try await arxiv.pdf(id)
        Task { await attach(pdf, to: bookmark.id) }
        return pdf.data
    }

    private func attached(_ id: ArxivID, to bookmark: Bookmark) async throws(KarakeepError) -> Data? {
        guard let asset = bookmark.assets.first(where: { $0.assetType == "pdf" }) else { return nil }
        let data: Data
        do {
            data = try await client.pdfData(id: asset.id)
        } catch .server(status: 404) {
            return nil
        }
        // A server can be set to print every page it saves, and then this is the abstract page.
        if asset.fileName?.contains(id.number.replacing("/", with: "_")) == true { return data }
        return await ArxivPDF.stamp(in: data)?.number == id.number ? data : nil
    }

    private func attach(_ pdf: ArxivPDF, to id: Bookmark.ID) async {
        guard !record.hasSaved(.file, of: id), !refused.contains(id), attaching.insert(id).inserted else { return }
        defer { attaching.remove(id) }
        do throws(KarakeepError) {
            let bookmark = try await client.bookmark(id: id)
            // A PDF link is about to become a PDF; a file that is there stays.
            guard case .link = bookmark.content, !bookmark.isBeingRead,
                  !bookmark.assets.contains(where: { $0.assetType == "pdf" }) else { return }
            let asset: String
            if let upload = uploads[id] {
                asset = upload
            } else {
                asset = try await client.uploadPDF(pdf.data, fileName: pdf.fileName)
                uploads[id] = asset
            }
            try await client.attachPDF(id: asset, toBookmark: id)
            uploads[id] = nil
            record.save(.file, of: id)
            if record.hasSaved(.details, of: id) { unsaved.remove(id) }
            await arxiv?.dropPDF(pdf.id)
            changed(try await client.bookmark(id: id))
        } catch {
            if error == .server(status: 413) { refused.insert(id) }
            if !record.hasSaved(.file, of: id) { unsaved.insert(id) }
        }
    }
}

extension Bookmark {
    /// The server has yet to fetch the page, and will then set the link's details or turn it into a file.
    fileprivate var isBeingRead: Bool {
        guard case .link(let link) = content else { return false }
        return link.crawlStatus == "pending"
    }
}
