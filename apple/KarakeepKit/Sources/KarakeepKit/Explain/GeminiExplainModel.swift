import Foundation

/// Google's Gemini, asked with the reader's own key. The key goes in a header, never in an address, which others may log.
public struct GeminiExplainModel: ExplainModel {
    private static let model = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash")!
    /// The selection and all that is around it: some four pages.
    private static let limit = 16_000

    private let key: @Sendable () -> String?
    private let session: URLSession

    /// `key` is asked for each time, so a new one counts at once.
    public init(key: @escaping @Sendable () -> String?, session: URLSession = GeminiExplainModel.quietSession) {
        self.key = key
        self.session = session
    }

    /// Leaves nothing of what was asked or answered on the disk.
    public static let quietSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 45
        return URLSession(configuration: configuration)
    }()

    public func explain(_ request: ExplainRequest, style: ExplainStyle) async throws(ExplainError) -> Explanation {
        guard let request = request.trimmed(toCharacters: Self.limit) else { throw .tooLong }
        let prompt = ExplainPrompt(request, style: style)
        guard let body = try? JSONEncoder().encode(Body(prompt.text, picture: request.picture)) else { throw .failed }
        var post = URLRequest(url: URL(string: Self.model.absoluteString + ":generateContent")!)
        post.httpMethod = "POST"
        post.setValue("application/json", forHTTPHeaderField: "Content-Type")
        post.httpBody = body
        let data = try await send(post)
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw .failed }
        if reply.promptFeedback?.blockReason != nil { throw .declined }
        guard let candidate = reply.candidates?.first else { throw .failed }
        switch candidate.finishReason {
        case "STOP", nil: break
        case "SAFETY", "RECITATION", "BLOCKLIST", "PROHIBITED_CONTENT", "SPII": throw .declined
        default: throw .failed
        }
        let text = candidate.content?.parts?.compactMap(\.text).joined() ?? ""
        guard let answer = try? JSONDecoder().decode(Answer.self, from: Data(text.utf8)),
              let explanation = answer.explanation.worded else { throw .failed }
        return Explanation(text: explanation, quote: prompt.source(answer.source))
    }

    /// Whether Gemini takes the key. Nothing else is sent.
    public func check() async throws(ExplainError) { _ = try await send(URLRequest(url: Self.model)) }

    private func send(_ request: URLRequest) async throws(ExplainError) -> Data {
        guard let key = key()?.worded else { throw .noKey }
        var request = request
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw error is URLError && (error as? URLError)?.code != .cancelled ? .offline : .failed
        }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        case 401, 403: throw .keyRefused
        // Also said of a request that is wrong in itself.
        case 400 where String(decoding: data, as: UTF8.self).contains("API_KEY_INVALID"): throw .keyRefused
        case 429: throw .limitReached
        default: throw .failed
        }
    }
}

private struct Body: Encodable {
    struct Part: Encodable {
        struct Picture: Encodable { let mimeType = "image/png"; let data: Data }
        var text: String?
        var inlineData: Picture?
    }
    struct Content: Encodable { var role: String?; let parts: [Part] }
    struct Configuration: Encodable {
        struct Thinking: Encodable { let thinkingLevel = "low" }
        struct Schema: Encodable {
            struct Kind: Encodable { let type: String }
            let type = "object"
            let properties = ["explanation": Kind(type: "string"), "source": Kind(type: "integer")]
            let required = ["explanation", "source"]
        }
        let responseMimeType = "application/json"
        let responseJsonSchema = Schema()
        let thinkingConfig = Thinking()
        let maxOutputTokens = 4000
    }

    let systemInstruction = Content(parts: [Part(text: ExplainPrompt.instructions)])
    let contents: [Content]
    let generationConfig = Configuration()

    init(_ text: String, picture: Data?) {
        contents = [Content(role: "user", parts: [Part(text: text)] + (picture.map { [Part(inlineData: .init(data: $0))] } ?? []))]
    }
}

private struct Reply: Decodable {
    struct Candidate: Decodable {
        struct Content: Decodable { struct Part: Decodable { let text: String? }; let parts: [Part]? }
        let content: Content?
        let finishReason: String?
    }
    struct Feedback: Decodable { let blockReason: String? }
    let candidates: [Candidate]?
    let promptFeedback: Feedback?
}

private struct Answer: Decodable { let explanation: String; let source: Int }
