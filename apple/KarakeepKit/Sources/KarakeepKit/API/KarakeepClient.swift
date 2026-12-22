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
}

/// Read-only Karakeep client. Has no way to send anything but GET.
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

    public func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] {
        try await fetch(HighlightsEnvelope.self, path: "/api/v1/bookmarks/\(Self.segment(id))/highlights").highlights
    }

    /// An authorised request for an asset's bytes; the caller fetches it.
    public func assetRequest(id: String) -> URLRequest {
        request(path: "/api/assets/\(Self.segment(id))", query: [])
    }

    /// The largest asset `assetData` will hold in memory.
    private static let assetLimit = 30 * 1024 * 1024

    /// An asset's bytes. A reply over 30 MB is refused, by its declared length where it has one.
    public func assetData(id: String) async throws(KarakeepError) -> Data {
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: assetRequest(id: id))
        } catch {
            throw .unreachable
        }
        // Stops the transfer on any early exit; does nothing once it has finished.
        defer { bytes.task.cancel() }
        let http = try Self.successful(response, isProbe: false)
        // A web page in place of the file means the address leads somewhere else.
        guard !Self.contentType(http).contains("text/html") else { throw .notKarakeep }
        guard response.expectedContentLength <= Self.assetLimit else { throw .decoding }
        var buffer: [UInt8] = []
        buffer.reserveCapacity(max(0, Int(response.expectedContentLength)))
        do {
            for try await byte in bytes {
                buffer.append(byte)
                if buffer.count > Self.assetLimit { break }
            }
        } catch {
            throw .unreachable
        }
        guard buffer.count <= Self.assetLimit else { throw .decoding }
        return Data(buffer)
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

    /// `isProbe` marks `/users/me`, where a 404 means "not a Karakeep server".
    private func fetch<T: Decodable>(_ type: T.Type, path: String, query: [(String, String)] = [],
                                     isProbe: Bool = false) async throws(KarakeepError) -> T {
        let data = try await send(request(path: path, query: query), isProbe: isProbe)
        do {
            return try JSON.decoder.decode(T.self, from: data)
        } catch {
            throw .decoding
        }
    }

    private func send(_ request: URLRequest, isProbe: Bool) async throws(KarakeepError) -> Data {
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
