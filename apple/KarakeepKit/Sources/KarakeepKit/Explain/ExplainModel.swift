/// Whatever writes the explanations.
public protocol ExplainModel: Sendable {
    func explain(_ request: ExplainRequest, style: ExplainStyle) async throws(ExplainError) -> Explanation
}
