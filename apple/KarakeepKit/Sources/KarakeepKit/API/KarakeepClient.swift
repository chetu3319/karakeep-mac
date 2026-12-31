import Foundation

/// A saved bookmark, and whether it was in the library before.
public struct AddedBookmark: Sendable, Equatable {
    public let bookmark: Bookmark
    public let alreadyExisted: Bool

    public init(bookmark: Bookmark, alreadyExisted: Bool) {
        self.bookmark = bookmark
        self.alreadyExisted = alreadyExisted
    }
}

public protocol KarakeepAPI: Sendable {
    func me() async throws(KarakeepError) -> User
    func stats() async throws(KarakeepError) -> UserStats
    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark>
    func lists() async throws(KarakeepError) -> [BookmarkList]
    func tags() async throws(KarakeepError) -> [Tag]
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark>
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark>
    /// The whole library's bookmarks that match, best first. The query can use Karakeep's own words, such as `is:fav` or `#tag`.
    func search(query: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark>
    func assetData(id: String) async throws(KarakeepError) -> Data
    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight]
    /// Every highlight there is, newest first.
    func highlights(cursor: String?, limit: Int) async throws(KarakeepError) -> Page<QuotedHighlight>
    func pdfData(id: String) async throws(KarakeepError) -> Data
    /// Drops this device's copies of files the server no longer has.
    func forgetPDFs(ids: Set<String>) async
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight
    func deleteHighlight(id: String) async throws(KarakeepError)
    func bookmark(id: String) async throws(KarakeepError) -> Bookmark
    func updateBookmark(id: String, _ change: BookmarkChange) async throws(KarakeepError)
    /// Stores a file that belongs to no bookmark yet, and gives its id.
    func uploadPDF(_ data: Data, fileName: String) async throws(KarakeepError) -> String
    func attachPDF(id: String, toBookmark bookmarkID: String) async throws(KarakeepError)
    /// Any other file, of a type that Karakeep takes. It belongs to no bookmark yet, and can't be deleted until it does.
    func uploadFile(_ data: Data, name: String, type: String) async throws(KarakeepError) -> String
    /// Puts an uploaded file with the bookmark's attachments.
    func attachFile(id: String, toBookmark bookmarkID: String) async throws(KarakeepError)
    /// Puts an uploaded file in the place of an attached one, which is deleted. "Not found" if that is gone.
    func replaceFile(id: String, with newID: String, ofBookmark bookmarkID: String) async throws(KarakeepError)
    /// An attached file's bytes, whatever its type. A larger one is refused.
    func fileData(id: String, limit: Int) async throws(KarakeepError) -> Data
    /// Saves a link. One that is already there is not saved twice.
    func addLink(_ url: URL) async throws(KarakeepError) -> AddedBookmark
    /// The bookmark of that address, if it is saved.
    func savedBookmark(at url: URL) async throws(KarakeepError) -> Bookmark.ID?
    /// Saves a standalone text bookmark.
    func addNote(text: String, title: String?) async throws(KarakeepError) -> Bookmark
    /// Puts a bookmark in a manual list.
    func addBookmark(id: String, toList listID: String) async throws(KarakeepError)
    func removeBookmark(id: String, fromList listID: String) async throws(KarakeepError)
    /// The manual lists a bookmark is in.
    func lists(ofBookmark id: String) async throws(KarakeepError) -> [BookmarkList]
    /// Gives a bookmark a tag, which is made if there is none of that name. Returns its id.
    func addTag(_ tag: TagChoice, toBookmark id: String) async throws(KarakeepError) -> String?
    func removeTag(_ tag: TagChoice, fromBookmark id: String) async throws(KarakeepError)
    /// Deletes a bookmark for good, with its highlights and files.
    func deleteBookmark(id: String) async throws(KarakeepError)
    /// Ends the key this client uses. The server lets a key end only itself.
    func revokeKey(id: String) async throws(KarakeepError)
}

/// A client that keeps no papers, searches nothing, or saves or deletes no bookmarks, refuses these.
extension KarakeepAPI {
    public func forgetPDFs(ids: Set<String>) async {}
    public func highlights(cursor: String?, limit: Int) async throws(KarakeepError) -> Page<QuotedHighlight> { throw .server(status: 501) }
    public func search(query: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> { throw .server(status: 501) }
    public func bookmark(id: String) async throws(KarakeepError) -> Bookmark { throw .server(status: 501) }
    public func updateBookmark(id: String, _ change: BookmarkChange) async throws(KarakeepError) { throw .server(status: 501) }
    public func uploadPDF(_ data: Data, fileName: String) async throws(KarakeepError) -> String { throw .server(status: 501) }
    public func attachPDF(id: String, toBookmark bookmarkID: String) async throws(KarakeepError) { throw .server(status: 501) }
    public func uploadFile(_ data: Data, name: String, type: String) async throws(KarakeepError) -> String { throw .server(status: 501) }
    public func attachFile(id: String, toBookmark bookmarkID: String) async throws(KarakeepError) { throw .server(status: 501) }
    public func replaceFile(id: String, with newID: String, ofBookmark bookmarkID: String) async throws(KarakeepError) { throw .server(status: 501) }
    public func fileData(id: String, limit: Int) async throws(KarakeepError) -> Data { throw .server(status: 501) }
    public func addLink(_ url: URL) async throws(KarakeepError) -> AddedBookmark { throw .server(status: 501) }
    public func savedBookmark(at url: URL) async throws(KarakeepError) -> Bookmark.ID? { throw .server(status: 501) }
    public func addNote(text: String, title: String?) async throws(KarakeepError) -> Bookmark { throw .server(status: 501) }
    public func addBookmark(id: String, toList listID: String) async throws(KarakeepError) { throw .server(status: 501) }
    public func removeBookmark(id: String, fromList listID: String) async throws(KarakeepError) { throw .server(status: 501) }
    public func lists(ofBookmark id: String) async throws(KarakeepError) -> [BookmarkList] { throw .server(status: 501) }
    public func addTag(_ tag: TagChoice, toBookmark id: String) async throws(KarakeepError) -> String? { throw .server(status: 501) }
    public func removeTag(_ tag: TagChoice, fromBookmark id: String) async throws(KarakeepError) { throw .server(status: 501) }
    public func deleteBookmark(id: String) async throws(KarakeepError) { throw .server(status: 501) }
    public func revokeKey(id: String) async throws(KarakeepError) { throw .server(status: 501) }
}

/// Karakeep client. It reads, and it writes only new links and notes, highlights, the details and PDF of arXiv papers, the lines on a paper's sections, a bookmark's
/// note, tags and lists and whether it is a favourite or archived, the deleting of a bookmark, and the ending of its own key.
public struct KarakeepClient: KarakeepAPI {
    private let address: ServerAddress
    private let apiKey: String
    private let session: URLSession
    private let files: PDFStore?

    /// - Parameter files: Where PDFs are kept once fetched. Without one, each is fetched every time.
    public init(address: ServerAddress, apiKey: String, session: URLSession = .shared, files: PDFStore? = nil) {
        self.address = address
        self.apiKey = apiKey
        self.session = session
        self.files = files
    }

    // MARK: Redaction (never expose the API key via print/dump/debugger)

    // MARK: Calls

    public func me() async throws(KarakeepError) -> User {
        try await fetch(User.self, path: "/api/v1/users/me", isProbe: true)
    }

    public func stats() async throws(KarakeepError) -> UserStats {
        try await fetch(UserStats.self, path: "/api/v1/users/me/stats")
    }

    public func bookmarks(cursor: String? = nil, limit: Int = 50, archived: Bool? = nil,
                          favourited: Bool? = nil) async throws(KarakeepError) -> Page<Bookmark> {
        var query = pagingQuery(cursor: cursor, limit: limit)
        if let archived { query.append(("archived", String(archived))) }
        if let favourited { query.append(("favourited", String(favourited))) }
        return try await bookmarkPage(path: "/api/v1/bookmarks", query: query)
    }

    public func bookmark(id: String) async throws(KarakeepError) -> Bookmark {
        var request = request(path: "/api/v1/bookmarks/\(Self.segment(id))", query: [])
        // It is asked for to see what has changed.
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return try decode(Bookmark.self, from: try await send(request))
    }

    public func search(query: String, cursor: String? = nil, limit: Int = 50) async throws(KarakeepError) -> Page<Bookmark> {
        try await bookmarkPage(path: "/api/v1/bookmarks/search",
                               query: [("q", query)] + pagingQuery(cursor: cursor, limit: limit))
    }

    public func lists() async throws(KarakeepError) -> [BookmarkList] {
        try await fetch(ListsEnvelope.self, path: "/api/v1/lists").lists
    }

    public func bookmarks(inList id: String, cursor: String? = nil, limit: Int = 50) async throws(KarakeepError) -> Page<Bookmark> {
        try await bookmarkPage(path: "/api/v1/lists/\(Self.segment(id))/bookmarks",
                               query: pagingQuery(cursor: cursor, limit: limit))
    }

    /// All tags, following `nextCursor` until the server has no more.
    public func tags() async throws(KarakeepError) -> [Tag] {
        var all: [Tag] = []
        var cursor: String?
        while true {
            let envelope = try await fetch(TagsEnvelope.self, path: "/api/v1/tags",
                                           query: cursor.map { [("cursor", $0)] } ?? [])
            all += envelope.tags
            guard let next = envelope.nextCursor, next != cursor else { return all }
            cursor = next
        }
    }

    public func bookmarks(withTag id: String, cursor: String? = nil, limit: Int = 50) async throws(KarakeepError) -> Page<Bookmark> {
        try await bookmarkPage(path: "/api/v1/tags/\(Self.segment(id))/bookmarks",
                               query: pagingQuery(cursor: cursor, limit: limit))
    }

    /// Every highlight on a bookmark; the server sends them all at once.
    public func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] {
        try await fetch(HighlightsEnvelope.self, path: "/api/v1/bookmarks/\(Self.segment(id))/highlights").highlights
    }

    public func highlights(cursor: String? = nil, limit: Int = 50) async throws(KarakeepError) -> Page<QuotedHighlight> {
        let envelope = try await fetch(AllHighlightsEnvelope.self, path: "/api/v1/highlights",
                                       query: pagingQuery(cursor: cursor, limit: limit))
        return Page(items: envelope.highlights, nextCursor: envelope.nextCursor)
    }

    public func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight {
        try decode(Highlight.self, from: try await send(try request(method: "POST", path: "/api/v1/highlights", body: new)))
    }

    public func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        let path = "/api/v1/highlights/\(Self.segment(id))"
        return try decode(Highlight.self, from: try await send(try request(method: "PATCH", path: path, body: change)))
    }

    /// One that is already gone counts as deleted.
    public func deleteHighlight(id: String) async throws(KarakeepError) {
        var request = request(path: "/api/v1/highlights/\(Self.segment(id))", query: [])
        request.httpMethod = "DELETE"
        do {
            _ = try await send(request)
        } catch .server(status: 404) {
        }
    }

    /// One that is already gone counts as deleted.
    public func deleteBookmark(id: String) async throws(KarakeepError) {
        var request = request(path: "/api/v1/bookmarks/\(Self.segment(id))", query: [])
        request.httpMethod = "DELETE"
        do {
            _ = try await send(request)
        } catch .server(status: 404) {
        }
    }

    public func revokeKey(id: String) async throws(KarakeepError) {
        _ = try await send(try request(method: "POST", path: "/api/trpc/apiKeys.revoke", body: ["json": ["id": id]]))
    }

    public func updateBookmark(id: String, _ change: BookmarkChange) async throws(KarakeepError) {
        _ = try await send(try request(method: "PATCH", path: "/api/v1/bookmarks/\(Self.segment(id))", body: change))
    }

    public func uploadPDF(_ data: Data, fileName: String) async throws(KarakeepError) -> String {
        try await uploadFile(data, name: fileName, type: "application/pdf")
    }

    public func uploadFile(_ data: Data, name fileName: String, type: String) async throws(KarakeepError) -> String {
        struct Reply: Decodable { let assetId: String }
        let boundary = "karakeep-\(UUID().uuidString)"
        // The name goes in a header, so nothing that could end it.
        let name = fileName.filter { $0.isASCII && ($0.isLetter || $0.isNumber || " ._-".contains($0)) }
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\n".utf8)
        body.append(Data("Content-Type: \(type)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = request(path: "/api/v1/assets", query: [])
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try decode(Reply.self, from: try await send(request)).assetId
    }

    public func attachPDF(id: String, toBookmark bookmarkID: String) async throws(KarakeepError) {
        try await attach(id, as: "pdf", to: bookmarkID)
    }

    public func attachFile(id: String, toBookmark bookmarkID: String) async throws(KarakeepError) {
        try await attach(id, as: "userUploaded", to: bookmarkID)
    }

    private func attach(_ id: String, as type: String, to bookmarkID: String) async throws(KarakeepError) {
        let path = "/api/v1/bookmarks/\(Self.segment(bookmarkID))/assets"
        _ = try await send(try request(method: "POST", path: path, body: ["id": id, "assetType": type]))
    }

    public func replaceFile(id: String, with newID: String, ofBookmark bookmarkID: String) async throws(KarakeepError) {
        let path = "/api/v1/bookmarks/\(Self.segment(bookmarkID))/assets/\(Self.segment(id))"
        _ = try await send(try request(method: "PUT", path: path, body: ["assetId": newID]))
    }

    public func addLink(_ url: URL) async throws(KarakeepError) -> AddedBookmark {
        struct Reply: Decodable { let alreadyExists: Bool? }
        let body = ["type": "link", "url": url.absoluteString]
        let data = try await createBookmark(body)
        return AddedBookmark(bookmark: try decode(Bookmark.self, from: data),
                             alreadyExisted: try decode(Reply.self, from: data).alreadyExists ?? false)
    }

    public func savedBookmark(at url: URL) async throws(KarakeepError) -> Bookmark.ID? {
        struct Reply: Decodable { let bookmarkId: String? }
        return try await fetch(Reply.self, path: "/api/v1/bookmarks/check-url", query: [("url", url.absoluteString)]).bookmarkId
    }

    public func addNote(text: String, title: String? = nil) async throws(KarakeepError) -> Bookmark {
        var body = ["type": "text", "text": text]
        body["title"] = Bookmark.clean(title)
        return try decode(Bookmark.self, from: try await createBookmark(body))
    }

    private func createBookmark(_ body: [String: String]) async throws(KarakeepError) -> Data {
        try await send(try request(method: "POST", path: "/api/v1/bookmarks", body: body))
    }

    public func addBookmark(id: String, toList listID: String) async throws(KarakeepError) {
        var request = request(path: "/api/v1/lists/\(Self.segment(listID))/bookmarks/\(Self.segment(id))", query: [])
        request.httpMethod = "PUT"
        _ = try await send(request)
    }

    public func removeBookmark(id: String, fromList listID: String) async throws(KarakeepError) {
        var request = request(path: "/api/v1/lists/\(Self.segment(listID))/bookmarks/\(Self.segment(id))", query: [])
        request.httpMethod = "DELETE"
        _ = try await send(request)
    }

    public func lists(ofBookmark id: String) async throws(KarakeepError) -> [BookmarkList] {
        try await fetch(ListsEnvelope.self, path: "/api/v1/bookmarks/\(Self.segment(id))/lists").lists
    }

    public func addTag(_ tag: TagChoice, toBookmark id: String) async throws(KarakeepError) -> String? {
        struct Reply: Decodable { let attached: [String] }
        return try decode(Reply.self, from: try await send(try tagRequest("POST", tag, id))).attached.first
    }

    public func removeTag(_ tag: TagChoice, fromBookmark id: String) async throws(KarakeepError) {
        _ = try await send(try tagRequest("DELETE", tag, id))
    }

    private func tagRequest(_ method: String, _ tag: TagChoice, _ id: String) throws(KarakeepError) -> URLRequest {
        let body = switch tag {
        case .id(let id): ["tagId": id]
        case .name(let name): ["tagName": name]
        }
        return try request(method: method, path: "/api/v1/bookmarks/\(Self.segment(id))/tags", body: ["tags": [body]])
    }

    /// An authorised request for an asset's bytes; the caller fetches it.
    public func assetRequest(id: String) -> URLRequest {
        request(path: "/api/assets/\(Self.segment(id))", query: [])
    }

    /// The largest asset each call will hand on.
    private static let assetLimit = 30 * 1024 * 1024
    private static let pdfLimit = 200 * 1024 * 1024

    /// An asset's bytes. A reply over 30 MB is refused.
    public func assetData(id: String) async throws(KarakeepError) -> Data {
        let data = try await asset(assetRequest(id: id))
        guard data.count <= Self.assetLimit else { throw .decoding }
        return data
    }

    /// A PDF's bytes, from this device if it has been fetched before. One over 200 MB is refused, as soon as its size is known.
    public func pdfData(id: String) async throws(KarakeepError) -> Data {
        guard let files else { return try await asset(assetRequest(id: id), upTo: Self.pdfLimit) }
        if let kept = await files.data(for: fileKey(id)) { return kept }
        let turn = await files.emptied
        let data = try await asset(assetRequest(id: id), upTo: Self.pdfLimit)
        await files.keep(data, for: fileKey(id), turn: turn)
        return data
    }

    public func forgetPDFs(ids: Set<String>) async {
        for id in ids { await files?.remove(fileKey(id)) }
    }

    /// Two servers can have the same id for different files.
    private func fileKey(_ id: String) -> String { address.string + "\n" + id }

    public func fileData(id: String, limit: Int) async throws(KarakeepError) -> Data {
        var request = assetRequest(id: id)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return try await asset(request, upTo: limit, canBePage: true)
    }

    private func asset(_ request: URLRequest, upTo limit: Int, canBePage: Bool = false) async throws(KarakeepError) -> Data {
        let guardian = SizeLimit(limit)
        let data: Data
        do {
            data = try await asset(request, delegate: guardian, canBePage: canBePage)
        } catch {
            throw guardian.exceeded ? .tooLarge : error
        }
        guard data.count <= limit else { throw .tooLarge }
        return data
    }

    private func asset(_ request: URLRequest, delegate: (any URLSessionTaskDelegate)? = nil, canBePage: Bool = false)
        async throws(KarakeepError) -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: delegate)
        } catch {
            throw .unreachable
        }
        let http = try Self.successful(response, isProbe: false)
        // A web page in place of the file means the address leads somewhere else.
        guard canBePage || !Self.contentType(http).contains("text/html") else { throw .notKarakeep }
        return data
    }

    // MARK: Plumbing

    private func pagingQuery(cursor: String?, limit: Int) -> [(String, String)] {
        var query: [(String, String)] = [("limit", String(limit))]
        if let cursor { query.append(("cursor", cursor)) }
        return query
    }

    private func bookmarkPage(path: String, query: [(String, String)]) async throws(KarakeepError) -> Page<Bookmark> {
        let envelope = try await fetch(BookmarksEnvelope.self, path: path, query: query)
        return Page(items: envelope.bookmarks, nextCursor: envelope.nextCursor)
    }

    private func request(path: String, query: [(String, String)]) -> URLRequest {
        var string = address.string + path
        if !query.isEmpty {
            string += "?" + query.map { "\(Self.encode($0.0))=\(Self.encode($0.1))" }.joined(separator: "&")
        }
        // The address is validated and every segment is percent-encoded, so this cannot fail in practice.
        var request = URLRequest(url: URL(string: string) ?? address.url, timeoutInterval: 30)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func request(method: String, path: String, body: some Encodable) throws(KarakeepError) -> URLRequest {
        var request = request(path: path, query: [])
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            request.httpBody = try JSONEncoder().encode(body)
        } catch {
            throw .decoding
        }
        return request
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws(KarakeepError) -> T {
        do {
            return try JSON.decoder.decode(T.self, from: data)
        } catch {
            throw .decoding
        }
    }

    /// `isProbe` marks `/users/me`, where a 404 means "not a Karakeep server".
    private func fetch<T: Decodable>(_ type: T.Type, path: String, query: [(String, String)] = [],
                                     isProbe: Bool = false) async throws(KarakeepError) -> T {
        try decode(T.self, from: try await send(request(path: path, query: query), isProbe: isProbe))
    }

    private func send(_ request: URLRequest, isProbe: Bool = false) async throws(KarakeepError) -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            // Any transport failure (URLError or cancellation) is reported without its text.
            throw .unreachable
        }
        let http = try Self.successful(response, isProbe: isProbe)
        // "No content" has no type to check.
        guard http.statusCode == 204 || Self.contentType(http).contains("json") else { throw .notKarakeep }
        return data
    }

    /// The reply as HTTP, if its status is 2xx.
    private static func successful(_ response: URLResponse, isProbe: Bool) throws(KarakeepError) -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else { throw .notKarakeep }
        switch http.statusCode {
        case 200..<300: return http
        case 401, 403: throw .unauthorized
        case 404 where isProbe: throw .notKarakeep
        default: throw .server(status: http.statusCode)
        }
    }

    private static func contentType(_ response: HTTPURLResponse) -> String {
        response.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
    }

    private static let unreserved = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    private static func segment(_ id: String) -> String { encode(id) }
}

extension KarakeepClient: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "KarakeepClient(\(address.string))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror {
        Mirror(self, children: ["address": address.string], displayStyle: .struct)
    }
}

/// Stops a download that is, or says it is, larger than the limit, so it never fills memory.
final class SizeLimit: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let limit: Int64
    private let lock = NSLock()
    private var watching: [NSKeyValueObservation] = []
    private var over = false

    var exceeded: Bool { lock.withLock { over } }

    init(_ limit: Int) { self.limit = Int64(limit) }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let check: @Sendable (URLSessionTask) -> Void = { [weak self] task in
            guard let self, max(task.countOfBytesReceived, task.countOfBytesExpectedToReceive) > limit else { return }
            lock.withLock { over = true }
            task.cancel()
        }
        let observations = [
            task.observe(\.countOfBytesReceived) { task, _ in check(task) },
            task.observe(\.countOfBytesExpectedToReceive) { task, _ in check(task) },
        ]
        lock.withLock { watching = observations }
    }
}
