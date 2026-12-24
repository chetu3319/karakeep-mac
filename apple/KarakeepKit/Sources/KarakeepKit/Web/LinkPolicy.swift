import Foundation

/// What to do with an address a page wants to open.
public enum LinkPolicy: Sendable, Equatable {
    /// Load it where the page asked.
    case allow
    /// It wanted a new window; load it in this one.
    case openHere
    case block

    public static func isWeb(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), url.host?.isEmpty == false else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// The links in a PDF that may be handed to the system.
    public static func opensFromPDF(_ url: URL) -> Bool {
        isWeb(url) || url.scheme?.lowercased() == "mailto"
    }

    /// `newWindow`: a `target=_blank` link or `window.open`. `mainFrame`: the page itself, not a frame in it.
    public static func decide(_ url: URL?, newWindow: Bool, mainFrame: Bool) -> LinkPolicy {
        guard let url else { return .block }
        if isWeb(url) { return newWindow ? .openHere : .allow }
        // Frames that a page fills in itself.
        let inFrame = ["about", "blob", "data"].contains(url.scheme?.lowercased())
        return inFrame && !mainFrame && !newWindow ? .allow : .block
    }
}
