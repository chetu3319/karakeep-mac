import Foundation

public protocol KarakeepAPI: Sendable {
    func me() async throws(KarakeepError) -> User
    func stats() async throws(KarakeepError) -> UserStats
    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark>
    func lists() async throws(KarakeepError) -> [BookmarkList]
    func tags() async throws(KarakeepError) -> [Tag]
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark>
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark>
    func assetData(id: String) async throws(KarakeepError) -> Data
    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight]
    func pdfData(id: String) async throws(KarakeepError) -> Data
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight
    func deleteHighlight(id: String) async throws(KarakeepError)
}

/// Karakeep client. It reads, and it writes only highlights.
public struct KarakeepClient: KarakeepAPI {
    private let address: ServerAddress
    private let apiKey: String
    private let session: URLSession

    public init(address: ServerAddress, apiKey: String, session: URLSession = .shared) {
        self.address = address
        self.apiKey = apiKey
        self.session = session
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
        try await fetch(Bookmark.self, path: "/api/v1/bookmarks/\(Self.segment(id))")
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

    /// A PDF's bytes. One over 200 MB is refused, as soon as its size is known.
    public func pdfData(id: String) async throws(KarakeepError) -> Data {
        let guardian = SizeLimit(Self.pdfLimit)
        let data: Data
        do {
            data = try await asset(assetRequest(id: id), delegate: guardian)
        } catch {
            throw guardian.exceeded ? .tooLarge : error
        }
        guard data.count <= Self.pdfLimit else { throw .tooLarge }
        return data
    }

    private func asset(_ request: URLRequest, delegate: (any URLSessionTaskDelegate)? = nil)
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
        guard !Self.contentType(http).contains("text/html") else { throw .notKarakeep }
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
        guard Self.contentType(http).contains("json") else { throw .notKarakeep }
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
private final class SizeLimit: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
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
