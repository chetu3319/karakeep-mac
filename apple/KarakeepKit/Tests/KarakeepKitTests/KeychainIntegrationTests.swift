import Foundation
import Security
import Testing
@testable import KarakeepKit

private let testService = "com.chetu3319.karakeep.tests"

/// An unsigned `swift test` runner may lack the entitlement the data-protection keychain needs (-34018).
private let keychainUnavailable: Bool = {
    let probe: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: testService,
        kSecAttrAccount as String: "probe",
        kSecUseDataProtectionKeychain as String: true,
    ]
    var add = probe
    add[kSecValueData as String] = Data("probe".utf8)
    let status = SecItemAdd(add as CFDictionary, nil)
    SecItemDelete(probe as CFDictionary)
    return status == errSecMissingEntitlement
}()

@Suite(.serialized) struct KeychainIntegrationTests {
    @Test(.disabled(if: keychainUnavailable, "Data-protection keychain needs an entitlement (-34018) the unsigned test runner lacks; covered by the Task 6 manual check."))
    func saveLoadOverwriteDelete() throws {
        let store = KeychainCredentialStore(service: testService)
        let address = try ServerAddress.parse("https://keychain-test.example.ts.net")
        defer { try? store.deleteKey(for: address) }

        #expect(try store.key(for: address) == nil)
        try store.save(key: "first", for: address)
        #expect(try store.key(for: address) == "first")
        try store.save(key: "second", for: address)
        #expect(try store.key(for: address) == "second")
        try store.deleteKey(for: address)
        #expect(try store.key(for: address) == nil)
        try store.deleteKey(for: address)
    }
}
