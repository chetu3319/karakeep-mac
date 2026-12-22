import Foundation

/// Why a web page isn't on screen.
public struct WebFailure: Sendable, Equatable {
    public enum Reason: Sendable, Equatable {
        case offline, hostNotFound, cannotConnect, timedOut, notSecure, notAPage, crashed, other
    }

    public let reason: Reason
    /// What failed to load, when that is known.
    public let url: URL?

    public init(_ reason: Reason, url: URL?) {
        self.reason = reason
        self.url = url
    }

    /// Nil when nothing went wrong: a load that was stopped, replaced by another, or turned away by our own policy.
    public init?(_ error: any Error, url: URL?) {
        let error = error as NSError
        let failing = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? url
        // 102: interrupted by a policy decision. 204: media that plays in place of a page.
        if error.domain == "WebKitErrorDomain", [102, 204].contains(error.code) { return nil }
        guard error.domain == NSURLErrorDomain else { self.init(.other, url: failing); return }
        switch error.code {
        case NSURLErrorCancelled: return nil
        case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff:
            self.init(.offline, url: failing)
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: self.init(.hostNotFound, url: failing)
        case NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost: self.init(.cannotConnect, url: failing)
        case NSURLErrorTimedOut: self.init(.timedOut, url: failing)
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
             NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
             NSURLErrorServerCertificateNotYetValid, NSURLErrorClientCertificateRejected,
             NSURLErrorClientCertificateRequired, NSURLErrorAppTransportSecurityRequiresSecureConnection:
            self.init(.notSecure, url: failing)
        default: self.init(.other, url: failing)
        }
    }

    private var site: String { url?.host() ?? "the site" }

    public var title: String {
        switch reason {
        case .offline: "You're offline"
        case .hostNotFound: "Couldn't find \(site)"
        case .cannotConnect: "Couldn't connect to \(site)"
        case .timedOut: "\(url?.host() ?? "The site") took too long to answer"
        case .notSecure: "Couldn't connect securely to \(site)"
        case .notAPage: "This file can't be shown here"
        case .crashed: "This page stopped working"
        case .other: "Couldn't load this page"
        }
    }

    public var message: String {
        switch reason {
        case .offline: "Connect to the internet, then try again."
        case .hostNotFound: "The address may be wrong, or the site may be gone."
        case .cannotConnect, .timedOut: "The site may be down. Try again in a moment."
        case .notSecure: "The page wasn't loaded, to keep what you send private."
        case .notAPage: "Open it in Safari to download it."
        case .crashed: "Try again to load it afresh."
        case .other: "Try again, or open it in Safari."
        }
    }
}
