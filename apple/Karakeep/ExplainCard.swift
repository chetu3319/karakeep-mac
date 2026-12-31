import KarakeepKit
import SwiftUI

struct ExplainCard: View {
    let reader: PDFReader
    let width: CGFloat
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #else
    @State private var showsKey = false
    #endif

    private var explainer: Explainer { reader.explainer }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space3) {
            AIKicker()
            switch explainer.phase {
            case .writing:
                HStack(spacing: Metrics.space2) {
                    ProgressView().controlSize(.small)
                    Text("Reading the passage…").foregroundStyle(Color.kk.inkMuted)
                }
                .font(.kk.callout)
                styles
            case .ready(let explanation, let source):
                Text(verbatim: explanation.text)
                    .font(.kk.body)
                    .foregroundStyle(Color.kk.ink)
                    .fixedSize(horizontal: false, vertical: true)
                DottedRule(.sub)
                if let source { link(source) } else {
                    Text("Background, not from this paper")
                        .font(.kk.callout)
                        .foregroundStyle(Color.kk.inkMuted)
                }
                HStack(spacing: Metrics.space2) {
                    styles
                    Spacer(minLength: 0)
                    Button("Save as note") { explainer.saveAsNote() }
                }
            case .failed(let error):
                Text(error.message)
                    .font(.kk.callout)
                    .foregroundStyle(Color.kk.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if error.remedy != nil || explainer.style != .plain {
                    HStack(spacing: Metrics.space2) {
                        switch error.remedy {
                        case .key(let title): Button(title, action: showKey)
                        case .retry: Button("Try again") { explainer.retry() }
                        case nil: EmptyView()
                        }
                        // The way back to the first answer.
                        if explainer.style != .plain { styles }
                    }
                }
            }
        }
        .modifier(WordsCardFrame(label: "Explanation", width: width, edge: .kk.violet, dots: .ai) { explainer.close() })
        .onChange(of: explainer.phase) { announce($1) }
        #if os(iOS)
        .sheet(isPresented: $showsKey) { AccountSheet() }
        #endif
    }

    private var styles: some View {
        HStack(spacing: Metrics.space2) {
            key("Simpler", .simpler)
            key("Example", .example)
        }
    }

    private func key(_ title: String, _ style: ExplainStyle) -> some View {
        let isChosen = explainer.style == style
        return Button(title) { explainer.choose(style) }
            .overlay {
                // Over the key's face, not the lip under it.
                if isChosen {
                    RoundedRectangle(cornerRadius: Metrics.radiusSm).strokeBorder(Color.kk.violetInk, lineWidth: 1.5).padding(.bottom, 2)
                }
            }
            .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func link(_ source: Explainer.Source) -> some View {
        Button { reader.show(source) } label: {
            Text(verbatim: "Page \(source.page + 1): “\(source.quote)”")
                .font(.kk.callout)
                .foregroundStyle(Color.kk.violetInk)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show it in the paper")
        .accessibilityHint("Shows it in the paper")
    }

    private func showKey() {
        #if os(macOS)
        openSettings()
        #else
        showsKey = true
        #endif
    }

    private func announce(_ phase: Explainer.Phase) {
        switch phase {
        case .writing: break
        case .ready(let explanation, _): AccessibilityNotification.Announcement(explanation.text).post()
        case .failed(let error): AccessibilityNotification.Announcement(error.message).post()
        }
    }
}

/// Over what a model wrote, and before the key that asks it to.
struct AIKicker: View {
    var body: some View {
        Text(verbatim: "AI")
            .font(.kk.kicker)
            .tracking(0.88)
            .foregroundStyle(Color.kk.violetInk)
    }
}

extension ExplainError {
    enum Remedy: Equatable {
        case key(String)
        case retry
    }

    var message: String {
        switch self {
        case .noKey: "Add your Gemini key to use Explain."
        case .keyRefused: "Gemini didn't accept your key."
        case .limitReached: "Gemini's limit is reached. Try again later."
        case .offline: "Can't reach Gemini. Check your connection."
        case .tooLong: "Select a shorter passage to explain."
        case .declined: "Gemini wouldn't explain this passage."
        case .failed: "Couldn't explain this."
        }
    }

    var remedy: Remedy? {
        switch self {
        case .noKey: .key("Add key")
        case .keyRefused: .key("Change key")
        case .limitReached, .offline, .failed: .retry
        case .tooLong, .declined: nil
        }
    }
}

#if DEBUG
/// For `-sampleLibrary`, which contacts nothing. With `-sampleNoKey YES` it first wants a key; any will do.
struct SampleExplainModel: ExplainModel {
    let hasKey: @Sendable () -> Bool

    func lines(for paper: PaperText) async throws(ExplainError) -> [Int: String] {
        if UserDefaults.standard.bool(forKey: "sampleNoKey"), !hasKey() { throw .noKey }
        try? await Task.sleep(for: .milliseconds(2500))
        return Dictionary(uniqueKeysWithValues: paper.parts.map { part in
            (part.id, "A sample line, not written by a model. It would say in a few words what “\(part.title)” finds.")
        })
    }

    func reason(for citation: CitationRequest) async throws(ExplainError) -> String? {
        if UserDefaults.standard.bool(forKey: "sampleNoKey"), !hasKey() { throw .noKey }
        try? await Task.sleep(for: .milliseconds(1100))
        return "This is a sample line, not written by a model. Cited as a source of what the sentence says about paper."
    }

    func explain(_ request: ExplainRequest, style: ExplainStyle) async throws(ExplainError) -> Explanation {
        if UserDefaults.standard.bool(forKey: "sampleNoKey"), !hasKey() { throw .noKey }
        try? await Task.sleep(for: .milliseconds(900))
        let text = switch style {
        case .plain: "This is a sample answer, not written by a model. Paper has a direction, like wood: it folds cleanly one way and cracks the other."
        case .simpler: "This is a sample answer, not written by a model. Paper has lines inside, and it likes to bend along them."
        case .example: "This is a sample answer, not written by a model. Suppose you tear a newspaper: one way the tear runs straight, the other way it wanders."
        }
        return Explanation(text: text, quote: "Tear a strip each way: the straight tear shows the grain.")
    }
}
#endif
