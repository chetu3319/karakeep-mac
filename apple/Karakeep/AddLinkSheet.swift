import KarakeepKit
import SwiftUI

/// An upright card: the page a link leads to, the link itself, and the list to put it in.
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
    @ScaledMetric(relativeTo: .title2) private var pageHeight = 176
    @ScaledMetric(relativeTo: .title2) private var tileSide = 56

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

    private var url: URL? { LinkAddress.url(from: text) }
    private var isSaving: Bool { saving != nil }

    var body: some View {
        VStack(spacing: Metrics.space4) {
            pageCard
            Group {
                linkBox
                ListMenu(lists: library.manualLists, choice: $list)
            }
            .disabled(isSaving)
            if let failure { warning(failure.message) }
            buttons
        }
        .padding(Metrics.space6)
        .frame(width: 380)
        .background(Color.kk.paper)
        .onAppear { isTyping = true }
        .onDisappear { saving?.cancel() }
        .onChange(of: text) { isPasted = abs($1.count - $0.count) > 1 }
        .task(id: url) { await lookUp() }
    }

    // MARK: Parts

    /// What the link leads to. Its height is fixed, so nothing under it moves as the page answers.
    private var pageCard: some View {
        VStack(spacing: Metrics.space3) {
            SiteTile(icon: page.icon, symbol: "link", side: tileSide)
            Text(heading)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(Color.kk.ink)
                .lineLimit(3)
                .help(heading)
                .accessibilityAddTraits(.isHeader)
            Text(caption)
                .font(.kk.kicker)
                .textCase(.uppercase)
                .tracking(0.88)
                .foregroundStyle(Color.kk.inkMuted)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .frame(height: pageHeight)
        .accessibilityElement(children: .combine)
    }

    private var heading: String {
        guard let url else { return "Add a link" }
        return page.title ?? Self.site(url)
    }

    private var caption: String {
        guard let url else { return "Paste it below" }
        return switch page {
        case .none, .looking: "Looking up the title…"
        case .found(let title, _): title == nil ? "No title found" : Self.site(url)
        }
    }

    /// A well, as the system has no field this large. It takes the click anywhere in it.
    private var linkBox: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusMd)
        return TextField("Link", text: $text, prompt: Text(verbatim: " "), axis: .vertical)
            .labelsHidden()
            .textFieldStyle(.plain)
            // At `.title2` macOS leaves out the last line of a wrapped address.
            .font(.title3)
            .foregroundStyle(Color.kk.ink)
            .multilineTextAlignment(.center)
            .lineLimit(1...4)
            .textContentType(.URL)
            .autocorrectionDisabled()
            .focused($isTyping)
            .onSubmit(save)
            // A field's own prompt is not centred once it has a colour.
            .overlay {
                if text.isEmpty {
                    Text(verbatim: "https://example.com/page")
                        .font(.title3)
                        .foregroundStyle(Color.kk.inkMuted)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(Metrics.space3)
            .frame(maxWidth: .infinity)
            .frame(height: 136)
            .background {
                shape.fill(Color.kk.paperSunk.shadow(.inner(color: .black.opacity(0.14), radius: 1, y: 1)))
                shape.strokeBorder(isTyping ? Color.kk.signal : .kk.hairline, lineWidth: isTyping ? 2 : 1)
            }
            .contentShape(shape)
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

    private var buttons: some View {
        HStack(spacing: Metrics.space3) {
            Button(role: .cancel) {
                saving?.cancel()
                dismiss()
            } label: {
                Text("Cancel").frame(maxWidth: .infinity)
            }
            .keyboardShortcut(.cancelAction)
            Button(action: save) {
                // The word holds the height while the spinner shows.
                Text("Save")
                    .opacity(isSaving ? 0 : 1)
                    .frame(maxWidth: .infinity)
                    .overlay { if isSaving { ProgressView().controlSize(.small).accessibilityLabel("Saving") } }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.kk.signal)
            .keyboardShortcut(.defaultAction)
            .disabled(url == nil || isSaving)
        }
        .controlSize(.large)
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

/// The system's menu, opened by a row like a line on a printed form.
private struct ListMenu: View {
    let lists: [(list: BookmarkList, depth: Int)]
    @Binding var choice: BookmarkList.ID?

    var body: some View {
        let chosen = lists.first { $0.list.id == choice }?.list
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusMd)
        Menu {
            Picker("List", selection: $choice) {
                Text("No list").tag(BookmarkList.ID?.none)
                ForEach(lists, id: \.list.id) { entry in
                    Text(name(of: entry.list, depth: entry.depth)).tag(BookmarkList.ID?.some(entry.list.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: Metrics.space2) {
                Text("List")
                    .font(.kk.kicker)
                    .textCase(.uppercase)
                    .tracking(0.88)
                    .foregroundStyle(Color.kk.greenInk)
                Spacer(minLength: Metrics.space2)
                if let emoji = chosen?.emoji { Text(emoji) }
                Text(chosen?.name ?? "No list")
                    .foregroundStyle(chosen == nil ? Color.kk.inkMuted : .kk.ink)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.kk.caption)
                    .foregroundStyle(Color.kk.inkMuted)
            }
            .font(.kk.body)
            .padding(.horizontal, Metrics.space3)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background {
                // Raised: press it.
                shape.fill(Color.kk.keyEdge).offset(y: 2)
                shape.fill(Color.kk.paperRaised)
                shape.strokeBorder(Color.kk.hairline, lineWidth: 1)
            }
            .contentShape(shape)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .padding(.bottom, 2)
        .accessibilityLabel("List")
        .accessibilityValue(chosen?.name ?? "No list")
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
