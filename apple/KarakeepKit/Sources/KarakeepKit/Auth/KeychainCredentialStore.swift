import Foundation
import Security

/// Stores API keys as generic passwords, account = server address, where the Share button can read them too.
///
/// On the Mac that is the login keychain, whose items name the programs that may read them. The data-protection keychain
/// needs a provisioning profile, which on a free developer account runs out after a week, and the app with it. On iPad,
/// where an app always has a profile, it is a keychain group.
public struct KeychainCredentialStore: CredentialStore {
    public struct Failure: Error, Equatable, CustomStringConvertible {
        public let status: OSStatus
        public var description: String { "Keychain error \(status)" }
    }

    private let service: String
    private let reader: URL?
    private let group: String?

    /// - Parameters:
    ///   - reader: On the Mac, the extension inside this app that may read the keys as well.
    ///   - group: On iPad, the keychain group the app and its extension are both in.
    public init(service: String = "com.chetu3319.karakeep", reader: URL? = nil, group: String? = nil) {
        self.service = service
        self.reader = reader
        self.group = group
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
        // One saved before there was a Share button is made anew, as only a new item can be shared.
        if shares, let saved = attributes(for: address), !isShared(saved) { return try replace(data, for: address) }
        let update = SecItemUpdate(
            query(for: address) as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        switch update {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            try add(data, for: address, shared: shares)
        default:
            throw Failure(status: update)
        }
    }

    public func deleteKey(for address: ServerAddress) throws {
        let status = SecItemDelete(query(for: address) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }

    // MARK: Sharing

    /// The servers there are keys for, the last one saved first. It reads no key.
    public func savedAddresses() -> [ServerAddress] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]] else { return [] }
        func date(_ item: [String: Any]) -> Date { item[kSecAttrModificationDate as String] as? Date ?? .distantPast }
        return items.sorted { date($0) > date($1) }
            .compactMap { ($0[kSecAttrAccount as String] as? String).flatMap { try? ServerAddress.parse($0) } }
    }

    /// Lets the Share button read keys that were saved before there was one, so that nobody has to sign in again.
    public func shareSavedKeys() {
        guard shares else { return }
        for address in savedAddresses() {
            guard let saved = attributes(for: address), !isShared(saved), let key = (try? key(for: address)) ?? nil else { continue }
            try? replace(Data(key.utf8), for: address)
        }
    }

    /// Whether the Share button can read the key for an address.
    func isShared(_ address: ServerAddress) -> Bool { attributes(for: address).map(isShared) ?? false }

    private func attributes(for address: ServerAddress) -> [String: Any]? {
        var query = query(for: address)
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? [String: Any]
    }

    private func replace(_ data: Data, for address: ServerAddress) throws {
        try deleteKey(for: address)
        // Better a key only the app can read than none.
        do { try add(data, for: address, shared: true) } catch { try add(data, for: address, shared: false) }
    }

    private func add(_ data: Data, for address: ServerAddress, shared: Bool) throws {
        var attributes = query(for: address)
        attributes[kSecValueData as String] = data
        if shared { try share(&attributes) }
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    #if os(macOS)
    /// Kept on the item itself, as reading who may read it is not possible without asking the person.
    private static let mark = "Shared with the Share button"

    private var shares: Bool { reader != nil }

    private func isShared(_ attributes: [String: Any]) -> Bool { attributes[kSecAttrComment as String] as? String == Self.mark }

    /// Names this app and the extension, by their signatures, as the only ones that may read the item. Apple calls this
    /// deprecated, but has nothing else for an app without a provisioning profile.
    private func share(_ attributes: inout [String: Any]) throws {
        guard let reader else { return }
        var app: SecTrustedApplication?, other: SecTrustedApplication?, access: SecAccess?
        for status in [SecTrustedApplicationCreateFromPath(nil, &app),
                       SecTrustedApplicationCreateFromPath(reader.path(percentEncoded: false), &other)] where status != errSecSuccess {
            throw Failure(status: status)
        }
        let status = SecAccessCreate("Karakeep" as CFString, [app, other].compactMap(\.self) as CFArray, &access)
        guard status == errSecSuccess, let access else { throw Failure(status: status) }
        attributes[kSecAttrAccess as String] = access
        attributes[kSecAttrComment as String] = Self.mark
    }
    #else
    private var shares: Bool { group != nil }

    private func isShared(_ attributes: [String: Any]) -> Bool { attributes[kSecAttrAccessGroup as String] as? String == group }

    private func share(_ attributes: inout [String: Any]) throws { attributes[kSecAttrAccessGroup as String] = group }
    #endif
}
