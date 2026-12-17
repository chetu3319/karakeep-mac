import Testing
@testable import KarakeepKit

@Suite struct ServerAddressTests {
    @Test(arguments: [
        (" https://Example.ts.net/ ", "https://example.ts.net"),
        ("https://example.ts.net/api/v1/", "https://example.ts.net"),
        ("https://example.ts.net/api/v1", "https://example.ts.net"),
        ("HTTPS://EXAMPLE.ts.net", "https://example.ts.net"),
        ("https://host/sub/path", "https://host/sub/path"),
        ("https://host/sub/api/v1/", "https://host/sub"),
        ("https://host:8443/", "https://host:8443"),
    ])
    func normalises(input: String, expected: String) throws {
        #expect(try ServerAddress.parse(input).string == expected)
    }

    @Test(arguments: ["http://host", "HTTP://host:3000/"])
    func refusesHTTP(input: String) {
        #expect(throws: KarakeepError.insecureAddress) { try ServerAddress.parse(input) }
    }

    @Test(arguments: ["not a url", "", "   ", "example.com", "ftp://host", "https://"])
    func refusesJunk(input: String) {
        #expect(throws: KarakeepError.invalidAddress) { try ServerAddress.parse(input) }
    }
}
