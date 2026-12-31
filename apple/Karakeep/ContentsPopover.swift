import KarakeepKit
import SwiftUI

/// The list, from whatever opens it.
struct ContentsAnchor: ViewModifier {
    let contents: ContentsList?

    /// Under the button. On a Mac this is the side of the button, on iPad that of the list.
    #if os(macOS)
    private static let edge = Edge.bottom
    #else
    private static let edge = Edge.top
    #endif

    func body(content: Content) -> some View {
        content.popover(isPresented: Binding { contents?.isOpen == true } set: { if !$0 { contents?.close() } }, arrowEdge: Self.edge) {
            if let contents {
                ContentsPopover(contents: contents)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }
}

/// In the toolbar while a PDF with sections is on screen.
struct ContentsButton: View {
    let contents: ContentsList

    var body: some View {
        Button("Contents", systemImage: "list.bullet.indent") { contents.isOpen ? contents.close() : contents.open() }
            .help("Show the contents (⌃⌘C)")
            .modifier(ContentsAnchor(contents: contents))
    }
}

/// The sections, each with its page and a line on what it says. A press goes to one.
struct ContentsPopover: View {
    let contents: ContentsList
    var key = Explaining.key
    /// Chosen with the arrow keys.
    @State private var chosen: PaperSection.ID?
    @State private var hasScrolled = false
    @FocusState private var isFocused: Bool
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #else
    @State private var showsKey = false
    #endif

    private var hasAI: Bool { !contents.lines.isEmpty || contents.phase == .reading }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasAI {
                AIKicker()
                    .padding(.horizontal, Metrics.space4)
                    .padding(.top, Metrics.space4)
                    .padding(.bottom, Metrics.space1)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(contents.sections) { section in
                            ContentsRow(section: section, line: contents.lines[section.id], isHere: section.id == contents.hereID,
                                        isChosen: section.id == chosen) { contents.go(to: section) }
                                .id(section.id)
                        }
                    }
                    .padding(Metrics.space2)
                }
                .onAppear {
                    isFocused = true
                    show(contents.hereID, in: scroll)
                }
                .onScrollPhaseChange { if $1 == .interacting { hasScrolled = true } }
                // They push the rows apart.
                .onChange(of: contents.lines) { if !hasScrolled { show(chosen ?? contents.hereID, in: scroll) } }
                .focusable()
                .focused($isFocused)
                .focusEffectDisabled()
                // Outside what has the focus, or they aren't told.
                .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                    chosen = Self.next(after: chosen, by: press.key == .downArrow ? 1 : -1, of: contents.sections.map(\.id), here: contents.hereID)
                    if let chosen { scroll.scrollTo(chosen) }
                    return .handled
                }
                .onKeyPress(.return) {
                    guard let section = contents.sections.first(where: { $0.id == chosen }) else { return .ignored }
                    contents.go(to: section)
                    return .handled
                }
            }
            foot
        }
        // Less in a window that is narrower still.
        .frame(minWidth: 280, idealWidth: 380, maxWidth: 380)
        .frame(maxHeight: contents.mostHeight)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Contents")
        .onChange(of: key.saves) { contents.keyWasSaved() }
        .onChange(of: contents.phase) {
            if case .failed(let error) = $1 { AccessibilityNotification.Announcement(error.contentsMessage).post() }
        }
        #if os(iOS)
        .sheet(isPresented: $showsKey) { AccountSheet() }
        #endif
    }

    @ViewBuilder private var foot: some View {
        switch contents.phase {
        case .idle, .ready: EmptyView()
        case .reading:
            atFoot {
                HStack(spacing: Metrics.space2) {
                    ProgressView().controlSize(.small)
                    Text("Reading the paper…").foregroundStyle(Color.kk.inkMuted)
                }
            }
        case .failed(let error):
            atFoot {
                VStack(alignment: .leading, spacing: Metrics.space3) {
                    Text(error.contentsMessage)
                        .foregroundStyle(Color.kk.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    switch error.contentsRemedy {
                    case .key(let title): Button(title, action: showKey)
                    case .retry: Button("Try again") { contents.retry() }
                    }
                }
                .buttonStyle(KeyButtonStyle())
                .controlSize(.small)
            }
        }
    }

    private func atFoot(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Metrics.space3) {
            DottedRule(.sub)
            content()
        }
        .font(.kk.callout)
        .padding([.horizontal, .bottom], Metrics.space4)
        .padding(.top, Metrics.space1)
    }

    private func show(_ id: PaperSection.ID?, in scroll: ScrollViewProxy) {
        guard let id else { return }
        scroll.scrollTo(id, anchor: .center)
        // Once it is laid out.
        Task { scroll.scrollTo(id, anchor: .center) }
    }

    private func showKey() {
        #if os(macOS)
        contents.close()
        openSettings()
        #else
        showsKey = true
        #endif
    }

    /// The first press goes to where the reader is.
    static func next(after chosen: PaperSection.ID?, by step: Int, of ids: [PaperSection.ID], here: PaperSection.ID?) -> PaperSection.ID? {
        guard let chosen, let index = ids.firstIndex(of: chosen) else { return here ?? ids.first }
        return ids[min(max(index + step, 0), ids.count - 1)]
    }
}

private struct ContentsRow: View {
    let section: PaperSection
    let line: String?
    let isHere: Bool
    let isChosen: Bool
    let go: () -> Void
    @State private var isPointedAt = false

    #if os(macOS)
    private static let leastHeight: CGFloat = 28
    #else
    private static let leastHeight: CGFloat = 44
    #endif

    var body: some View {
        Button(action: go) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: Metrics.space3) {
                    Text(verbatim: section.title)
                        .font(section.level == 0 ? .kk.headline : .kk.body)
                        .foregroundStyle(Color.kk.ink)
                    Spacer(minLength: 0)
                    Text(verbatim: "\(section.place.page + 1)")
                        .font(.kk.numeral)
                        .foregroundStyle(Color.kk.inkMuted)
                }
                if let line {
                    Text(verbatim: line)
                        .font(.kk.callout)
                        .foregroundStyle(Color.kk.inkMuted)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
            .padding(.leading, Metrics.space2 + CGFloat(section.level) * Metrics.space4)
            .padding(.trailing, Metrics.space2)
            .frame(maxWidth: .infinity, minHeight: Self.leastHeight, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: Metrics.radiusMd)
                    .fill(Color.kk.ink.opacity(isChosen || isPointedAt ? 0.08 : 0))
            }
            .overlay(alignment: .leading) {
                if isHere { Capsule().fill(Color.kk.signal).frame(width: 3).padding(.vertical, 6) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isPointedAt = $0 }
        .accessibilityAddTraits(isHere ? .isSelected : [])
        .accessibilityLabel(["\(section.title), page \(section.place.page + 1)", line].compactMap(\.self).joined(separator: ". "))
        .accessibilityHint("Goes there")
    }
}

extension ExplainError {
    var contentsMessage: String {
        switch self {
        case .noKey: "Add your Gemini key to see a line on each section."
        case .keyRefused, .limitReached, .offline: message
        case .tooLong, .declined, .failed: "Couldn't summarise the sections."
        }
    }

    var contentsRemedy: Remedy {
        switch self {
        case .noKey, .keyRefused: remedy ?? .retry
        case .limitReached, .offline, .tooLong, .declined, .failed: .retry
        }
    }
}
