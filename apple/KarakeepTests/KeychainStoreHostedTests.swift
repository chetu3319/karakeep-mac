import Foundation
import Testing
import KarakeepKit

/// Runs inside the signed, sandboxed Karakeep app, so it exercises the real data-protection Keychain path.
@Suite struct KeychainStoreHostedTests {
    @Test func saveLoadOverwriteDelete() throws {
        let store = KeychainCredentialStore(service: "com.chetu3319.karakeep.tests")
        let address = try ServerAddress.parse("https://hosted-keychain-test.example")
        defer { try? store.deleteKey(for: address) }
        try store.deleteKey(for: address)

        #expect(try store.key(for: address) == nil)
        try store.save(key: "first", for: address)
        #expect(try store.key(for: address) == "first")
        try store.save(key: "second", for: address)
        #expect(try store.key(for: address) == "second")
        try store.deleteKey(for: address)
        #expect(try store.key(for: address) == nil)
    }
}
