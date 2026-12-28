import AppKit
import SwiftUI
import Testing
@testable import Karakeep
@testable import KarakeepKit

/// Uses the login keychain under a name of its own, with made-up keys. It never touches the app's item.
@MainActor @Suite(.serialized) struct SharedKeyTests {
    private static let service = "com.chetu3319.karakeep.tests"
    private let address = try! ServerAddress.parse("https://share-test.example.ts.net")
    private let extensionURL = Bundle.main.builtInPlugInsURL?.appending(path: "KarakeepShare.appex")

    @Test func theAppCarriesItsShareButton() throws {
        let share = try #require(extensionURL.flatMap(Bundle.init(url:)))
        #expect(share.bundleIdentifier == "com.chetu3319.karakeep.share")
        let about = try #require(share.object(forInfoDictionaryKey: "NSExtension") as? [String: Any])
        #expect(about["NSExtensionPointIdentifier"] as? String == "com.apple.share-services")
    }

    @Test func aKeySavedBeforeIsSharedAndKept() throws {
        let before = KeychainCredentialStore(service: Self.service)
        let store = KeychainCredentialStore(service: Self.service, reader: extensionURL)
        defer { try? store.deleteKey(for: address) }
        try before.save(key: "made-up", for: address)
        #expect(!store.isShared(address))
        store.shareSavedKeys()
        #expect(store.isShared(address))
        #expect(try store.key(for: address) == "made-up")
        #expect(store.savedAddresses() == [address])
        // Changing it leaves it shared.
        try store.save(key: "second", for: address)
        #expect(try store.key(for: address) == "second")
        #expect(store.isShared(address))
        try store.deleteKey(for: address)
        #expect(store.savedAddresses().isEmpty)
    }

    @Test func aNewKeyIsSharedAndAnOldOneOnSavingAgain() throws {
        let store = KeychainCredentialStore(service: Self.service, reader: extensionURL)
        defer { try? store.deleteKey(for: address) }
        try store.save(key: "one", for: address)
        #expect(store.isShared(address))
        try store.deleteKey(for: address)
        try KeychainCredentialStore(service: Self.service).save(key: "old", for: address)
        try store.save(key: "new", for: address)
        #expect(store.isShared(address))
        #expect(try store.key(for: address) == "new")
    }

    /// Without its extension the app must still be able to keep its own key.
    @Test func aMissingExtensionLosesNoKey() throws {
        let store = KeychainCredentialStore(service: Self.service, reader: URL(filePath: "/nowhere/KarakeepShare.appex"))
        defer { try? store.deleteKey(for: address) }
        try KeychainCredentialStore(service: Self.service).save(key: "made-up", for: address)
        store.shareSavedKeys()
        #expect(try store.key(for: address) == "made-up")
        #expect(!store.isShared(address))
    }
}

@MainActor @Suite struct SharedItemTests {
    private func item(_ urls: String...) -> NSExtensionItem {
        let item = NSExtensionItem()
        item.attachments = urls.map { NSItemProvider(object: NSURL(string: $0)!) }
        return item
    }

    @Test func theFirstWebLinkIsTaken() async {
        #expect(await SharedItem.link(in: [item("file:///etc/hosts", "https://example.com/a", "https://example.com/b")])
            == URL(string: "https://example.com/a"))
        #expect(await SharedItem.link(in: [item(), item("https://example.com/c")]) == URL(string: "https://example.com/c"))
    }

    @Test func nothingElseIs() async {
        #expect(await SharedItem.link(in: [item("file:///etc/hosts")]) == nil)
        #expect(await SharedItem.link(in: []) == nil)
        #expect(await SharedItem.link(in: ["text"]) == nil)
    }

    /// The link is there from the start, so its page is asked for at once and nothing waits for the keyboard.
    @Test func theFormAndTheMessageRender() {
        let form = LinkForm(lists: [], text: "https://example.com", paperTitle: { _ in nil },
                            add: { _, _ throws(AddFailure) in }, close: {})
        let size = NSHostingView(rootView: form).fittingSize
        #expect(size.width == 420 && size.height < 620)
        #expect(NSHostingView(rootView: ShareMessage(text: "Open Karakeep.", close: {})).fittingSize.height > 100)
    }
}
