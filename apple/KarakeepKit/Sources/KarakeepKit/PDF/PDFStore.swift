import CryptoKit
import Foundation

/// PDFs from the server, kept on this device so that each is fetched only once. What an asset's id leads to never changes, so a kept
/// file is never out of date. The ones not opened for longest go first when there is no more room.
public actor PDFStore {
    private let folder: URL?
    private let limit: Int
    /// Goes up when all is thrown away, so that nothing asked for before is kept after.
    private(set) var emptied = 0

    /// - Parameters:
    ///   - folder: Nil to keep nothing.
    ///   - limit: In bytes, for all of them together.
    public init(folder: URL?, limit: Int = 500 * 1024 * 1024) {
        self.folder = folder
        self.limit = limit
    }

    func data(for key: String) -> Data? {
        // Mapped: pages of the file are read as they are drawn.
        guard let file = file(for: key), let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        // When it was last opened.
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
        return data
    }

    /// - Parameter turn: What `emptied` was when the file was asked for.
    func keep(_ data: Data, for key: String, turn: Int) {
        // One that isn't a PDF would be just as useless the next time, and trying again has to ask the server.
        guard turn == emptied, let folder, let file = file(for: key), data.count <= limit,
              data.prefix(1024).range(of: Data("%PDF".utf8)) != nil else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard (try? data.write(to: file, options: .atomic)) != nil else { return }
        makeRoom(in: folder)
    }

    func remove(_ key: String) {
        if let file = file(for: key) { try? FileManager.default.removeItem(at: file) }
    }

    /// With the account.
    public func empty() {
        emptied += 1
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private func makeRoom(in folder: URL) {
        let facts: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(facts))) ?? []
        var kept = 0
        let known = files.compactMap { file in (try? file.resourceValues(forKeys: facts)).map { (file, $0) } }
        for (file, facts) in known.sorted(by: { $0.1.contentModificationDate ?? .distantPast > $1.1.contentModificationDate ?? .distantPast }) {
            kept += facts.fileSize ?? 0
            if kept > limit { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// The key has an id from the server in it, so it is never used as a path.
    private func file(for key: String) -> URL? {
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder?.appending(path: name + ".pdf", directoryHint: .notDirectory)
    }
}
