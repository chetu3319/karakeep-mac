import Foundation
import Testing
@testable import KarakeepKit

private func url(_ string: String) -> URL { URL(string: string)! }

@Suite struct WebTests {
    @Test func onlyWebLinksHaveAPage() {
        func web(_ content: BookmarkContent) -> URL? { Bookmark(id: "b", createdAt: .now, content: content).webURL }
        #expect(web(.link(LinkContent(url: url("https://example.test/a")))) == url("https://example.test/a"))
        #expect(web(.link(LinkContent(url: url("HTTP://example.test")))) != nil)
        for other in ["mailto:a@example.test", "file:///etc/hosts", "javascript:alert(1)", "ftp://example.test", "https:"] {
            #expect(web(.link(LinkContent(url: url(other)))) == nil, "\(other)")
        }
        #expect(web(.text(TextContent(text: "https://example.test"))) == nil)
        #expect(web(.asset(AssetContent(assetType: "pdf", assetId: "a"))) == nil)
        #expect(web(.unknown(type: "x")) == nil)
    }

    @Test(arguments: [
        ("https://example.test/a", "http://www.Example.test/a/#part", true),
        ("https://example.test", "https://example.test/", true),
        ("https://example.test:443/a", "https://example.test/a?", true),
        ("https://example.test/a?id=1", "https://example.test/a?id=2", false),
        ("https://example.test/a", "https://example.test/A", false),
        ("https://example.test/a", "https://other.test/a", false),
        ("https://example.test:8443/a", "https://example.test/a", false),
        ("https://example.test/#/one", "https://example.test/#/two", false),
        ("https://example.test/#!one", "https://example.test/", false),
    ]) func samePage(a: String, b: String, same: Bool) throws {
        #expect((try #require(PageAddress(url(a))) == PageAddress(url(b))) == same)
    }

    @Test func otherSchemesAreNoPage() {
        #expect(PageAddress(nil) == nil)
        #expect(PageAddress(url("about:blank")) == nil)
    }

    @Test func linkPolicy() {
        func decide(_ string: String, new: Bool = false, main: Bool = true) -> LinkPolicy {
            LinkPolicy.decide(url(string), newWindow: new, mainFrame: main)
        }
        #expect(decide("https://example.test") == .allow)
        #expect(decide("http://example.test") == .allow)
        #expect(decide("https://example.test", new: true) == .openHere)
        #expect(decide("https://example.test", main: false) == .allow)
        for other in ["mailto:a@example.test", "tel:1", "file:///etc/hosts", "javascript:1", "itms-apps://x", "about:blank",
                      "data:text/html,x", "blob:https://example.test/1"] {
            #expect(decide(other) == .block, "\(other)")
            #expect(decide(other, new: true) == .block, "\(other)")
        }
        for own in ["about:blank", "about:srcdoc", "data:text/html,x", "blob:https://example.test/1"] {
            #expect(decide(own, main: false) == .allow, "\(own)")
        }
        #expect(decide("file:///etc/hosts", main: false) == .block)
        #expect(LinkPolicy.decide(nil, newWindow: false, mainFrame: true) == .block)
    }

    @Test func stoppedLoadsAreNotFailures() {
        #expect(WebFailure(URLError(.cancelled), url: nil) == nil)
        #expect(WebFailure(NSError(domain: "WebKitErrorDomain", code: 102), url: nil) == nil)
        #expect(WebFailure(NSError(domain: "WebKitErrorDomain", code: 204), url: nil) == nil)
    }

    @Test(arguments: [
        (.notConnectedToInternet, .offline), (.cannotFindHost, .hostNotFound), (.dnsLookupFailed, .hostNotFound),
        (.cannotConnectToHost, .cannotConnect), (.timedOut, .timedOut), (.serverCertificateUntrusted, .notSecure),
        (.appTransportSecurityRequiresSecureConnection, .notSecure), (.badServerResponse, .other),
    ] as [(URLError.Code, WebFailure.Reason)]) func failureReasons(code: URLError.Code, reason: WebFailure.Reason) throws {
        let page = url("https://example.test/a")
        let failure = try #require(WebFailure(URLError(code), url: page))
        #expect(failure == WebFailure(reason, url: page))
        #expect(!failure.title.isEmpty && !failure.message.isEmpty)
    }

    @Test func failureNamesTheAddressThatFailed() throws {
        let error = URLError(.cannotFindHost, userInfo: [NSURLErrorFailingURLErrorKey: url("https://moved.test/")])
        #expect(try #require(WebFailure(error, url: url("https://example.test"))).title == "Couldn't find moved.test")
    }
}

@Suite struct PDFLinkTests {
    @Test func aPDFOpensOnlyWebAndMailLinks() {
        for good in ["https://example.test", "HTTP://example.test/a", "mailto:a@example.test"] {
            #expect(LinkPolicy.opensFromPDF(URL(string: good)!), "\(good)")
        }
        for bad in ["file:///etc/hosts", "javascript:1", "tel:1", "itms-apps://x", "https:", "data:text/html,x"] {
            #expect(!LinkPolicy.opensFromPDF(URL(string: bad)!), "\(bad)")
        }
    }
}
