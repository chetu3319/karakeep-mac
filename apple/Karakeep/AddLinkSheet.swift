import KarakeepKit
import SwiftUI

/// A Details page being made, of the same parts: where the link leads, its title, and the clipping with the link and its list.
struct AddLinkSheet: View {
    let library: Library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkDetails) private var linkDetails
    @State private var text: String
    @State private var list: BookmarkList.ID?
    @State private var failure: AddFailure?
    /// The request under way.
    @State private var saving: Task<Void, Never>?
    @State private var page = LinkedPage.none
    /// The text last changed by more than a keystroke, so the address is whole.
    @State private var isPasted = true
    @FocusState private var isTyping: Bool

    init(library: Library, text: String = "", failure: AddFailure? = nil) {
        self.library = library
        _text = State(initialValue: text)
        _failure = State(initialValue: failure)
        // The list being looked at, if a link can be put in it.
        var looking: BookmarkList.ID?
        if case .list(let id) = library.selection, library.manualLists.contains(where: { $0.list.id == id }) {
            looking = id
        }
        _list = State(initialValue: looking)
    }

    #if os(macOS)
    private static let titleLines = 3
    private static let wellHeight: CGFloat = 120
    private static let gap = Metrics.space6
    #else
    /// Lower and wider, so that all of it is in sight above the keyboard in landscape.
    private static let titleLines = 1
    private static let wellHeight: CGFloat = 48
    private static let gap = Metrics.space4
    #endif

    private var url: URL? { LinkAddress.url(from: text) }
    private var isSaving: Bool { saving != nil }

    var body: some View {
        sheet
        .background(Color.kk.paperRaised)
        .onAppear { isTyping = true }
        .onDisappear { saving?.cancel() }
        .onChange(of: text) { isPasted = abs($1.count - $0.count) > 1 }
        .task(id: url) { await lookUp() }
    }

    // MARK: Parts

    private var form: some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            heading
            clipping
            if let failure { warning(failure.message) }
            #if os(macOS)
            keys
            #endif
        }
        .padding(.horizontal, Metrics.space8)
        .padding(.vertical, Self.gap + Metrics.space2)
    }

    @ViewBuilder private var sheet: some View {
        #if os(macOS)
        form.frame(width: 420)
        #else
        // With larger text the keyboard can still cover some, so the form scrolls and its keys stay in sight.
        ScrollView { form.padding(.bottom, -Metrics.space4) }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                keys
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Metrics.space8)
                    .padding(.top, Metrics.space3)
                    .padding(.bottom, Metrics.space4)
                    .background(Color.kk.paperRaised)
            }
            .frame(idealWidth: 560, maxWidth: 560)
            .presentationSizing(.fitted)
            .presentationBackground(Color.kk.paperRaised)
        #endif
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: Metrics.space3) {
            SourceHeading(icon: page.icon, symbol: "link", name: url.map(Self.site) ?? "New bookmark", facts: facts)
            // Its lines are kept free, so nothing under it moves when the title arrives.
            Text(page.title ?? "Add a link")
                .font(.kk.readingTitle)
                .foregroundStyle(Color.kk.ink)
                .lineLimit(Self.titleLines, reservesSpace: true)
                .help(page.title ?? "")
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var facts: String {
        switch page {
        case .none: "Link"
        case .looking: "Link · Finding title…"
        case .found(let title, _): title == nil ? "Link · No title found" : "Link"
        }
    }

    /// The object a link is on the Details page, with its two facts open to change.
    private var clipping: some View {
        VStack(alignment: .leading, spacing: Metrics.space4) {
            linkField
            DottedRule(.sub)
            ListRow(lists: library.manualLists, choice: $list)
        }
        .disabled(isSaving)
        .padding(.horizontal, Metrics.space4)
        .padding(.vertical, Self.gap)
        .background { ObjectSurface(TornEdgeShape()) }
    }

    /// The well a highlight's note is written in, larger. It takes the click anywhere in it.
    private var linkField: some View {
        TextField("Link", text: $text, prompt: Text(verbatim: " "), axis: .vertical)
            .labelsHidden()
            .textFieldStyle(.plain)
            .font(.kk.body)
            .foregroundStyle(Color.kk.ink)
            .lineLimit(1...6)
            .textContentType(.URL)
            .autocorrectionDisabled()
            .focused($isTyping)
            .onSubmit(save)
            #if os(iOS)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            // In a field of several lines Return only breaks the line here, so it is taken to mean Save. A pasted break is not.
            .onChange(of: text) {
                guard $1.count == $0.count + 1, $1.filter(\.isNewline).count > $0.filter(\.isNewline).count else { return }
                text = $0
                save()
            }
            #endif
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Paste a link")
                        .font(.kk.body)
                        .foregroundStyle(Color.kk.inkMuted)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(Metrics.space3)
            .frame(maxWidth: .infinity, minHeight: Self.wellHeight, alignment: .topLeading)
            .background(Color.kk.paperSunk, in: RoundedRectangle(cornerRadius: Metrics.radiusSm))
            .contentShape(Rectangle())
            .onTapGesture { isTyping = true }
    }

    private func warning(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Metrics.space2) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .foregroundStyle(Color.kk.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.kk.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The way out first, as wherever the app offers one.
    private var keys: some View {
        HStack(spacing: Metrics.space3) {
            Button("Cancel", role: .cancel) {
                saving?.cancel()
                dismiss()
            }
            .buttonStyle(KeyButtonStyle())
            .keyboardShortcut(.cancelAction)
            Button(isSaving ? "Saving…" : "Save", action: save)
                .buttonStyle(KeyButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(url == nil || isSaving)
        }
    }

    // MARK: Work

    private func save() {
        guard let url, !isSaving else { return }
        failure = nil
        saving = Task {
            do throws(AddFailure) {
                try await library.add(url, to: list)
                if !Task.isCancelled { dismiss() }
            } catch {
                if !Task.isCancelled {
                    failure = error
                    AccessibilityNotification.Announcement(error.message).post()
                }
            }
            saving = nil
            isTyping = true
        }
    }

    /// Asks the page for its title and icon, which are only shown: Karakeep reads the page itself once it is saved.
    private func lookUp() async {
        guard let url else { return page = .none }
        page = .looking
        // Typing passes through addresses of other sites, which are not to be asked.
        if !isPasted, (try? await Task.sleep(for: .milliseconds(900))) == nil { return }
        let found = await LinkedPage.found(url, by: linkDetails, papers: library.papers)
        if !Task.isCancelled { page = found }
    }

    private static func site(_ url: URL) -> String {
        Bookmark(id: "", createdAt: .now, content: .link(LinkContent(url: url))).domain ?? url.absoluteString
    }
}

/// What is known of the page a link leads to.
enum LinkedPage {
    case none, looking
    case found(title: String?, icon: CGImage?)

    var title: String? { if case .found(let title, _) = self { title } else { nil } }
    var icon: CGImage? { if case .found(_, let icon) = self { icon } else { nil } }

    /// As the Details page finds it, so that what is found here is there at once after saving.
    static func found(_ url: URL, by linkDetails: (any LinkDetailsProviding)?, papers: Papers) async -> LinkedPage {
        if let paper = ArxivID(url: url) { return .found(title: await papers.title(of: paper), icon: nil) }
        let unsaved = Bookmark(id: "", createdAt: .now, content: .link(LinkContent(url: url)))
        let details = await linkDetails?.details(for: unsaved)
        var icon: CGImage?
        if let data = details?.icon { icon = await ImageCache.decode(data) }
        // A post has words but no title.
        let title = details?.title ?? details?.post?.text?.nonBlank ?? details?.post?.author
        return .found(title: title, icon: icon)
    }
}

/// A fact whose value is a key, as a tag is. It opens the system's menu.
private struct ListRow: View {
    let lists: [(list: BookmarkList, depth: Int)]
    @Binding var choice: BookmarkList.ID?
    @ScaledMetric(relativeTo: .caption) private var labelWidth = 84

    var body: some View {
        let chosen = lists.first { $0.list.id == choice }?.list
        HStack(spacing: Metrics.space2) {
            Text("List")
                .font(.kk.kicker)
                .textCase(.uppercase)
                .tracking(0.88)
                .foregroundStyle(Color.kk.inkMuted)
                .frame(width: labelWidth, alignment: .leading)
                .accessibilityHidden(true)
            Menu {
                Picker("List", selection: $choice) {
                    Text("None").tag(BookmarkList.ID?.none)
                    ForEach(lists, id: \.list.id) { entry in
                        Text(name(of: entry.list, depth: entry.depth)).tag(BookmarkList.ID?.some(entry.list.id))
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: Metrics.space2) {
                    if let emoji = chosen?.emoji { Text(emoji) }
                    Text(chosen?.name ?? "None").lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(Color.kk.inkMuted)
                }
            }
            .menuStyle(.button)
            .buttonStyle(KeyButtonStyle())
            .controlSize(.small)
            .menuIndicator(.hidden)
            .accessibilityLabel("List")
            .accessibilityValue(chosen?.name ?? "None")
            Spacer(minLength: 0)
        }
    }

    /// Indented as the sidebar nests it.
    private func name(of list: BookmarkList, depth: Int) -> String {
        String(repeating: "\u{2003}", count: depth) + (list.emoji.map { "\($0) " } ?? "") + list.name
    }
}

// MARK: Menu command

extension FocusedValues {
    /// Whether the sheet is open, in a signed-in window.
    @Entry var isAddingLink: Binding<Bool>?
}

/// File ▸ Add Link…, where New would be.
struct AddLinkCommands: Commands {
    @FocusedValue(\.isAddingLink) private var isAddingLink

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Link…") { isAddingLink?.wrappedValue = true }
                .keyboardShortcut("n")
                .disabled(isAddingLink == nil)
        }
    }
}

#Preview("Add link, light") {
    Loaded { AddLinkSheet(library: $0) }
}
#Preview("Add link, dark") {
    Loaded { AddLinkSheet(library: $0, text: "example.com/page") }.environment(\.linkDetails, PreviewDetails(title: "Notes on a quieter interface")).preferredColorScheme(.dark)
}
#Preview("Add link, error") {
    Loaded { AddLinkSheet(library: $0, text: "example.com/page", failure: .link(.unreachable)) }
}
