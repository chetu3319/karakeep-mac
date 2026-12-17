import Foundation
import Security

/// Stores API keys as generic passwords in the user's login keychain (the item is bound to the signing app; the data-protection keychain needs a provisioning profile), account = server address.
public struct KeychainCredentialStore: CredentialStore {
    public struct Failure: Error, Equatable, CustomStringConvertible {
        public let status: OSStatus
        public var description: String { "Keychain error \(status)" }
    }

    private let service: String

    public init(service: String = "com.chetu3319.karakeep") {
        self.service = service
    }

    private func query(for address: ServerAddress) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: address.string,
        ]
    }

    public func key(for address: ServerAddress) throws -> String? {
        var query = query(for: address)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        case errSecItemNotFound:
            return nil
        default:
            throw Failure(status: status)
        }
    }

    public func save(key: String, for address: ServerAddress) throws {
        let data = Data(key.utf8)
        let update = SecItemUpdate(
            query(for: address) as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        switch update {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var attributes = query(for: address)
            attributes[kSecValueData as String] = data
            let status = SecItemAdd(attributes as CFDictionary, nil)
            guard status == errSecSuccess else { throw Failure(status: status) }
        default:
            throw Failure(status: update)
        }
    }

    public func deleteKey(for address: ServerAddress) throws {
        let status = SecItemDelete(query(for: address) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
