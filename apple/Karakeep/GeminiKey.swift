import KarakeepKit
import Observation
import SwiftUI

/// The reader's own Gemini key: checked once, then kept in the Keychain of this device, apart from Karakeep's.
@Observable @MainActor
final class GeminiKey {
    private(set) var isSaved: Bool
    private(set) var isChecking = false
    /// Why the last one wasn't saved.
    private(set) var problem: String?
    /// Goes up with each key saved, for what was waiting for one.
    private(set) var saves = 0

    @ObservationIgnored private let store: any CredentialStore
    @ObservationIgnored private let check: @Sendable (String) async -> ExplainError?

    init(store: any CredentialStore, check: @escaping @Sendable (String) async -> ExplainError?) {
        self.store = store
        self.check = check
        isSaved = Self.read(store) != nil
    }

    var value: String? { Self.read(store) }

    func save(_ typed: String) async {
        guard let key = typed.nonBlank, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        problem = nil
        switch await check(key) {
        // One that is over its limit is a key all the same.
        case nil, .limitReached:
            do {
                try store.save(key: key, for: Self.address)
                isSaved = true
                saves += 1
            } catch { problem = "The key couldn't be saved in the Keychain." }
        case .keyRefused: problem = ExplainError.keyRefused.message
        case .offline: problem = ExplainError.offline.message
        case .some: problem = "Couldn't check the key. Try again."
        }
    }

    func remove() {
        do {
            try store.deleteKey(for: Self.address)
            isSaved = false
            problem = nil
        } catch { problem = "The key couldn't be removed from the Keychain." }
    }

    /// The store keeps keys by the server they are for.
    private nonisolated static let address = try! ServerAddress.parse("https://generativelanguage.googleapis.com")

    nonisolated static func read(_ store: any CredentialStore) -> String? { ((try? store.key(for: address)) ?? nil)?.nonBlank }
}

/// What writes the explanations in this app, and with which key.
enum Explaining {
    /// The sample library and the tests leave the Keychain alone and contact nothing.
    private static let isStandIn = KarakeepApp.isHostingTests || KarakeepApp.usesSampleLibrary
    private static let store: any CredentialStore = isStandIn ? InMemoryCredentialStore()
        : KeychainCredentialStore(service: "com.chetu3319.karakeep.gemini")

    static let model: any ExplainModel = {
        #if DEBUG
        if KarakeepApp.usesSampleLibrary { return SampleExplainModel { GeminiKey.read(store) != nil } }
        #endif
        return GeminiExplainModel(key: { GeminiKey.read(store) })
    }()

    /// The lines on papers' sections, which are written once.
    static let lines = SectionLineStore(folder: isStandIn ? nil : .cachesDirectory.appending(path: "SectionLines", directoryHint: .isDirectory))

    /// And saved with their bookmarks, for the reader's other devices.
    @MainActor static func sharedLines(of library: Library) -> (any SharedLines)? { isStandIn ? nil : library.sharedLines }

    @MainActor static let key = GeminiKey(store: store) { typed in
        if isStandIn { return nil }
        do throws(ExplainError) {
            try await GeminiExplainModel(key: { typed }).check()
            return nil
        } catch { return error }
    }
}

/// In Settings on the Mac, and with the account on iPad.
struct GeminiKeySection: View {
    let key: GeminiKey
    @State private var typed = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space2) {
            Label("Explain", systemImage: "text.magnifyingglass")
                .font(.kk.kicker)
                .textCase(.uppercase)
                .tracking(0.88)
                .foregroundStyle(Color.kk.violetInk)
            HStack(spacing: Metrics.space3) {
                if key.isSaved {
                    Text("Your Gemini key is saved on this device.")
                        .font(.kk.body)
                        .foregroundStyle(Color.kk.ink)
                    Spacer(minLength: 0)
                    Button("Remove key") { key.remove() }
                } else {
                    SecureField("Gemini key", text: $typed)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(save)
                        .disabled(key.isChecking)
                    Button("Save key", action: save)
                        .disabled(typed.nonBlank == nil || key.isChecking)
                    if key.isChecking { ProgressView().controlSize(.small) }
                }
            }
            .buttonStyle(KeyButtonStyle())
            if let problem = key.problem {
                Text(problem)
                    .font(.kk.callout)
                    .foregroundStyle(Color.kk.ink)
            }
            Text("Selected text and the text around it is sent to Google when you use Explain. "
                 + "The first time you open Contents for a PDF, its text is sent too. "
                 + "On Google's free tier it may be used to improve its products. "
                 + "The lines are saved with the bookmark in Karakeep, for your other devices.")
                .font(.kk.callout)
                .foregroundStyle(Color.kk.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if !key.isSaved {
                Link("Where do I get a key?", destination: URL(string: "https://aistudio.google.com/apikey")!)
                    .font(.kk.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func save() {
        let new = typed
        Task {
            await key.save(new)
            if key.isSaved { typed = "" }
        }
    }
}
