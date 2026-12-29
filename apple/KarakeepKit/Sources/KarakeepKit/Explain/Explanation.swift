public struct Explanation: Sendable, Equatable {
    public let text: String
    /// The sentence of the paper it rests on, if there is one.
    public let quote: String?

    public init(text: String, quote: String?) {
        self.text = text
        self.quote = quote
    }
}

public enum ExplainError: Error, Equatable {
    case noKey, keyRefused, limitReached, offline, tooLong, declined, failed
}
