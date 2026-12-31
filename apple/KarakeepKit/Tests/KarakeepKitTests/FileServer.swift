import Foundation
@testable import KarakeepKit

/// One bookmark on a server that keeps files as Karakeep does: a new one gets an id of its own, and one in another's place too.
actor FileServer: KarakeepAPI {
    struct File { let name: String; let data: Data; var isAttached: Bool }

    static let bookmarkID = "b"
    private(set) var files: [String: File] = [:]
    /// What changed anything, and what was tried.
    private(set) var calls: [String] = []
    private(set) var reads = 0
    private let owner: String?
    private var others: [AssetRef] = []
    private var failures: [String: KarakeepError] = [:]
    private var meanwhile: [String: @Sendable (isolated FileServer) -> Void] = [:]
    private var made = 0

    init(owner: String? = "me") { self.owner = owner }

    var attached: [String] { files.filter(\.value.isAttached).keys.sorted() }
    var uploads: Int { calls.filter { $0 == "upload" }.count }
    func lines(in id: String) -> [Int: String]? { files[id].flatMap { SharedLinesFile($0.data)?.lines } }
    func have(_ assets: [AssetRef]) { others = assets }
    func fail(_ call: String, _ error: KarakeepError?) { failures[call] = error }
    /// Done once, just before the next such call.
    func before(_ call: String, _ act: @escaping @Sendable (isolated FileServer) -> Void) { meanwhile[call] = act }
    func put(_ data: Data?, as id: String, name: String = SharedLinesFile.name) { files[id] = File(name: name, data: data ?? Data(), isAttached: true) }
    func take(_ id: String) { files[id] = nil }

    private func note(_ call: String) throws(KarakeepError) {
        meanwhile.removeValue(forKey: call)?(self)
        calls.append(call)
        if let error = failures[call] { throw error }
    }

    func bookmark(id: String) async throws(KarakeepError) -> Bookmark {
        reads += 1
        meanwhile.removeValue(forKey: "read")?(self)
        if let error = failures["read"] { throw error }
        guard id == Self.bookmarkID else { throw .server(status: 404) }
        // In no order.
        let assets = files.filter(\.value.isAttached).sorted { $0.key > $1.key }
            .map { AssetRef(id: $0, assetType: "userUploaded", fileName: $1.name, size: $1.data.count) }
        return Bookmark(id: id, createdAt: .distantPast, content: .asset(AssetContent(assetType: "pdf", assetId: "paper")), assets: others + assets,
                        ownerID: owner)
    }

    func fileData(id: String, limit: Int) async throws(KarakeepError) -> Data {
        if let error = failures["file"] { throw error }
        guard let file = files[id] else { throw .server(status: 404) }
        guard file.data.count <= limit else { throw .tooLarge }
        return file.data
    }

    func uploadFile(_ data: Data, name: String, type: String) async throws(KarakeepError) -> String {
        try note("upload")
        guard type == "text/html" else { throw .server(status: 400) }
        made += 1
        files["new\(made)"] = File(name: name, data: data, isAttached: false)
        return "new\(made)"
    }

    func attachFile(id: String, toBookmark bookmarkID: String) async throws(KarakeepError) {
        try note("attach")
        guard bookmarkID == Self.bookmarkID, files[id] != nil else { throw .server(status: 404) }
        files[id]?.isAttached = true
    }

    func replaceFile(id: String, with newID: String, ofBookmark bookmarkID: String) async throws(KarakeepError) {
        try note("replace")
        guard bookmarkID == Self.bookmarkID, files[id] != nil, files[newID] != nil else { throw .server(status: 404) }
        files[id] = nil
        files[newID]?.isAttached = true
    }

    func me() async throws(KarakeepError) -> User {
        if let error = failures["me"] { throw error }
        return User(id: "me")
    }

    func stats() async throws(KarakeepError) -> UserStats { throw .decoding }
    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> { throw .decoding }
    func lists() async throws(KarakeepError) -> [BookmarkList] { throw .decoding }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { throw .decoding }
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> { throw .decoding }
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> { throw .decoding }
    func assetData(id: String) async throws(KarakeepError) -> Data { throw .decoding }
    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] { throw .decoding }
    func pdfData(id: String) async throws(KarakeepError) -> Data { throw .decoding }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight { throw .decoding }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight { throw .decoding }
    func deleteHighlight(id: String) async throws(KarakeepError) { throw .decoding }
}
