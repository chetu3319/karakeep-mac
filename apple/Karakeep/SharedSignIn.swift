import Foundation
import KarakeepKit

extension KeychainCredentialStore {
    /// The key that the app saves and the Share button reads. This file is in both.
    /// - Parameter extensions: The app's folder of extensions; the Share button needs none, as it only reads.
    static func shared(extensions: URL? = nil) -> KeychainCredentialStore {
        KeychainCredentialStore(reader: extensions?.appending(path: "KarakeepShare.appex"),
                                group: Bundle.main.object(forInfoDictionaryKey: "KarakeepKeychainGroup") as? String)
    }
}
