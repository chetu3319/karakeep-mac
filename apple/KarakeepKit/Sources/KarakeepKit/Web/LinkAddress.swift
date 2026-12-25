import Foundation

/// The link someone typed or pasted.
public enum LinkAddress {
    /// The web address it stands for, `https` if it names no scheme; nil if it is not one.
    public static func url(from text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(where: \.isWhitespace) else { return nil }
        // Only at the start: an address may carry another in its path or query.
        let hasScheme = text.prefixMatch(of: /[A-Za-z][A-Za-z0-9+.\-]*:\/\//) != nil
        guard let url = URL(string: hasScheme ? text : "https://" + text), LinkPolicy.isWeb(url),
              // `mailto:a@b.com` and `a@b.com` would otherwise be sites with a user name.
              hasScheme || url.user() == nil,
              let host = url.host(), !host.contains("%") else { return nil }
        // A lone word is more likely a slip than a site.
        let isSite = host.split(separator: ".").count > 1 || host.lowercased() == "localhost" || host.contains(":")
        return isSite ? url : nil
    }
}
