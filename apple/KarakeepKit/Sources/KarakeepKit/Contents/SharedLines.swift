import Foundation

/// The lines on papers' sections that the reader's devices share. What fails here is only told by nil: Contents works without.
public protocol SharedLines: Sendable {
    /// - Parameters:
    ///   - key: What the PDF is known by (`SectionLineStore.key`).
    ///   - titles: Of the sections the lines must be for.
    func lines(of bookmark: Bookmark.ID, key: String, titles: [String]) async -> [Int: String]?
    /// Gives the lines that are shared from now on: another device's if it was first, and nil if none could be saved.
    func save(_ lines: [Int: String], of bookmark: Bookmark.ID, key: String, titles: [String]) async -> [Int: String]?
}

/// Those in a small file attached to the bookmark in Karakeep (`SharedLinesFile`).
public actor KarakeepLines: SharedLines {
    private let client: any KarakeepAPI
    private var readerID: String?
    /// Bookmarks that can't be written to, so that nothing is uploaded for them again.
    private var refused: Set<Bookmark.ID> = []
    /// Uploaded but not attached yet. Karakeep has no way to delete such a file, so it is used the next time.
    private var uploads: [Bookmark.ID: (data: Data, asset: String)] = [:]

    public init(client: any KarakeepAPI) { self.client = client }

    public func lines(of bookmark: Bookmark.ID, key: String, titles: [String]) async -> [Int: String]? {
        (try? await look(at: bookmark, key: key, titles: titles))?.lines
    }

    public func save(_ lines: [Int: String], of bookmark: Bookmark.ID, key: String, titles: [String]) async -> [Int: String]? {
        guard !refused.contains(bookmark), let data = SharedLinesFile(pdf: key, titles: titles, lines: lines).data() else { return nil }
        do throws(KarakeepError) {
            let found = try await look(at: bookmark, key: key, titles: titles)
            if let lines = found.lines { return lines }
            guard try await isReaders(found.bookmark) else { throw .unauthorized }
            do throws(KarakeepError) {
                try await put(data, in: found)
            } catch .server(status: 404) where !found.files.isEmpty {
                // Another device replaced it first.
                let newer = try await look(at: bookmark, key: key, titles: titles)
                if let lines = newer.lines { return lines }
                try await put(data, in: newer)
            }
            return lines
        } catch {
            if error == .unauthorized { refused.insert(bookmark) }
            // It may be the upload that is gone.
            if error == .server(status: 404) { uploads[bookmark] = nil }
            return nil
        }
    }

    private struct Found {
        let bookmark: Bookmark
        /// All of that name, by id.
        let files: [AssetRef]
        /// Those of the first that fits.
        let lines: [Int: String]?
    }

    private func look(at id: Bookmark.ID, key: String, titles: [String]) async throws(KarakeepError) -> Found {
        let bookmark = try await client.bookmark(id: id)
        let files = bookmark.assets.filter { $0.assetType == "userUploaded" && $0.fileName == SharedLinesFile.name }.sorted { $0.id < $1.id }
        for file in files {
            do throws(KarakeepError) {
                if let read = SharedLinesFile(try await client.fileData(id: file.id, limit: SharedLinesFile.limit)), read.pdf == key,
                   read.titles == titles { return Found(bookmark: bookmark, files: files, lines: read.lines) }
            } catch .tooLarge {
            } catch .server(status: 404) {
            }
        }
        return Found(bookmark: bookmark, files: files, lines: nil)
    }

    private func put(_ data: Data, in found: Found) async throws(KarakeepError) {
        let id = found.bookmark.id
        let asset: String
        if let upload = uploads[id], upload.data == data {
            asset = upload.asset
        } else {
            asset = try await client.uploadFile(data, name: SharedLinesFile.name, type: SharedLinesFile.type)
            uploads[id] = (data, asset)
        }
        // The reader may have signed out.
        if Task.isCancelled { throw .unreachable }
        if let old = found.files.first {
            try await client.replaceFile(id: old.id, with: asset, ofBookmark: id)
        } else {
            try await client.attachFile(id: asset, toBookmark: id)
        }
        uploads[id] = nil
    }

    /// Asked before anything is uploaded for a bookmark in another's list. Older servers don't say whose it is.
    private func isReaders(_ bookmark: Bookmark) async throws(KarakeepError) -> Bool {
        guard let owner = bookmark.ownerID else { return true }
        if readerID == nil { readerID = try await client.me().id }
        return owner == readerID
    }
}
