import Foundation

/// An API key the server made for this app, and the id to revoke it by.
public struct IssuedKey: Sendable, Decodable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let id: String
    public let key: String

    public init(id: String, key: String) {
        self.id = id
        self.key = key
    }

    // Never the key, as with `KarakeepClient`.
    public var description: String { "IssuedKey(\(id))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["id": id], displayStyle: .struct) }
}

/// Trades an email and password for an API key, as Karakeep's own mobile app and extension do. The password goes in this one request
/// and is kept nowhere.
public enum PasswordSignIn {
    private struct Reply: Decodable {
        struct Result: Decodable { let data: Contents }
        struct Contents: Decodable { let json: IssuedKey }
        let result: Result
    }

    public static func issueKey(at address: ServerAddress, email: String, password: String, keyName: String = keyName(),
                                session: URLSession = .shared) async throws(KarakeepError) -> IssuedKey {
        guard let url = URL(string: address.string + "/api/trpc/apiKeys.exchange") else { throw .invalidAddress }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            request.httpBody = try JSONEncoder().encode(["json": ["email": email, "password": password, "keyName": keyName]])
        } catch {
            throw .decoding
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: NoRedirects())
        } catch {
            throw .unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw .notKarakeep }
        switch http.statusCode {
        case 200..<300: break
        case 401: throw .wrongPassword
        case 403: throw .passwordRefused
        case 429: throw .tooManyTries
        case 300..<400, 404, 405: throw .notKarakeep
        default: throw .server(status: http.statusCode)
        }
        guard http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("json") == true else { throw .notKarakeep }
        do {
            return try JSONDecoder().decode(Reply.self, from: data).result.data.json
        } catch {
            throw .decoding
        }
    }

    /// What the key is called in Karakeep's settings. The server takes each name once, so it ends in a few random letters.
    public static func keyName() -> String {
        #if os(macOS)
        let device = "Mac"
        #else
        let device = "iPad"
        #endif
        return "Karakeep for \(device) (\(UUID().uuidString.prefix(6).lowercased()))"
    }
}

/// A redirect could carry the password to another site, so none is followed.
final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}
