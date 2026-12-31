/// Whatever writes the explanations.
public protocol ExplainModel: Sendable {
    func explain(_ request: ExplainRequest, style: ExplainStyle) async throws(ExplainError) -> Explanation
    /// What a paper is cited for at one place, in a sentence. Nil if the text there doesn't say.
    func reason(for citation: CitationRequest) async throws(ExplainError) -> String?
}

extension ExplainModel {
    public func reason(for citation: CitationRequest) async throws(ExplainError) -> String? { nil }
}
