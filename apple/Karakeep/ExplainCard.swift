import KarakeepKit
import SwiftUI

/// Where the card goes: under the words, or over them where there is more room, so that they stay in sight.
struct ExplainPlace {
    enum Side { case below, above, pinned }

    let first: CGRect
    let last: CGRect
    let height: CGFloat
    let pane: CGSize
    let topInset: CGFloat

    static let gap: CGFloat = 8
    /// About an answer's height, so that it doesn't have to change sides when it comes.
    private static let usual: CGFloat = 260

    private var below: CGFloat { pane.height - last.maxY }
    private var above: CGFloat { first.minY - topInset }

    var side: Side {
        let wanted = max(height, Self.usual) + 2 * Self.gap
        if below >= wanted { return .below }
        if above >= wanted { return .above }
        let better = below >= above ? Side.below : .above
        return fits(better) ? better : .pinned
    }

    func fits(_ side: Side) -> Bool {
        switch side {
        case .below: below >= height + 2 * Self.gap
        case .above: above >= height + 2 * Self.gap
        case .pinned: true
        }
    }

    func origin(side: Side, width: CGFloat) -> CGPoint {
        let x = max(Self.gap, min(last.maxX - width / 2, pane.width - width - Self.gap))
        let y = switch side {
        case .below: last.maxY + Self.gap
        case .above: first.minY - Self.gap - height
        // The words fill the pane: at its foot, for as long as they are there.
        case .pinned: max(min(pane.height - height - Self.gap, last.maxY + Self.gap), first.minY)
        }
        return CGPoint(x: x.rounded(), y: y.rounded())
    }
}

/// The open explanation over the pages. It goes where its words go.
struct ExplainOverlay: View {
    let reader: PDFReader
    let topInset: CGFloat
    var key = Explaining.key
    @State private var height: CGFloat = 0
    /// Kept for as long as it is open, however the pages are scrolled.
    @State private var side: ExplainPlace.Side?

    private static let width: CGFloat = 340

    var body: some View {
        let explainer = reader.explainer
        GeometryReader { pane in
            if explainer.isOpen, let first = explainer.lines.first, let last = explainer.lines.last {
                let place = ExplainPlace(first: first, last: last, height: height, pane: pane.size, topInset: topInset)
                let side = side ?? place.side
                let width = min(Self.width, pane.size.width - 2 * ExplainPlace.gap)
                let origin = place.origin(side: side, width: width)
                ExplainCard(reader: reader, width: width)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
                    .modifier(Arriving(from: UnitPoint(x: min(max((last.maxX - origin.x) / width, 0), 1), y: side == .below ? 0 : 1)))
                    .id(explainer.opened)
                    .offset(x: origin.x, y: origin.y)
                    .onChange(of: height, initial: true) {
                        if $1 > 0, self.side.map({ !place.fits($0) }) ?? true { self.side = place.side }
                    }
                    .onChange(of: CGRect(origin: origin, size: CGSize(width: width, height: height)), initial: true) { explainer.card = $1 }
            }
        }
        .onChange(of: explainer.opened) { side = nil }
        .onChange(of: key.saves) {
            // What there was no key for, or not a good one.
            if [.failed(.noKey), .failed(.keyRefused)].contains(explainer.phase) { explainer.retry() }
        }
    }
}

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
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusMd)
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
        .buttonStyle(KeyButtonStyle())
        .controlSize(.small)
        .padding(Metrics.space4)
        .frame(width: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        // The guide's `float`, of the card alone: around it all it would be the keys' too.
        .background { shape.fill(Color.kk.paperRaised).shadow(color: .black.opacity(0.16), radius: 14, y: 10) }
        .overlay { shape.strokeBorder(Color.kk.violet, style: Dots.ai.style) }
        .contentShape(shape)
        // What the keys don't use must not reach the page underneath.
        .onTapGesture {}
        .background {
            Button("Close") { explainer.close() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Explanation")
        .accessibilityAction(.escape) { explainer.close() }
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
