/// The highlight count beside a web page.
public enum HighlightCount {
    /// `found` is nil until the page has settled.
    public static func text(total: Int, found: Int?) -> String {
        if let found, found < total { return "\(found) of \(total) found" }
        return switch total {
        case 0: "No highlights"
        case 1: "1 highlight"
        default: "\(total) highlights"
        }
    }
}
