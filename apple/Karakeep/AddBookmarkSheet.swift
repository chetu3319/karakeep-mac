import KarakeepKit
import SwiftUI

/// A new bookmark, laid out like its Details page.
struct AddBookmarkSheet: View {
    let library: Library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkDetails) private var linkDetails
    @State private var draft: BookmarkDraft
    @State private var list: BookmarkList.ID?
    @State private var failure: AddFailure?
    @State private var saving = false
    @State private var page = LinkedPage.none
    @State private var isPasted = true
    @FocusState private var isTyping: Bool
    @ScaledMetric(relativeTo: .body) private var pitch: CGFloat = 24
    @State private var stubHeight: CGFloat = 56

    init(library: Library, text: String = "", failure: AddFailure? = nil) {
        self.library = library
        _draft = State(initialValue: BookmarkDraft(text: text))
        _failure = State(initialValue: failure)
        if case .list(let id) = library.selection, library.manualLists.contains(where: { $0.list.id == id }) {
            _list = State(initialValue: id)
        }
    }

    /// The page supplies the initial value. Only a reader's edit becomes a custom title.
    private var title: Binding<String> {
        Binding {
            draft.title ?? page.title ?? ""
        } set: { value in
            draft.title = value
        }
    }

    private var isLinkView: Bool {
        switch draft.content {
        case .link(_, let note): return note == nil
        case .note: return draft.text.nonBlank == nil
        case .multipleLinks: return false
        }
    }

    private var hasLink: Bool { isLinkView || draft.url != nil }

    private var canSave: Bool {
        guard !saving else { return false }
        if case .list = failure { return list != nil }
        return draft.lengthWarning == nil && draft.text.nonBlank != nil
    }

    var body: some View {
        sheet
            .background(Color.kk.paperRaised)
            .interactiveDismissDisabled(saving)
            .onAppear { isTyping = true }
            .onChange(of: draft.text) { old, new in
                isPasted = abs(new.utf16.count - old.utf16.count) > 1
                if failure?.saved == nil { failure = nil }
            }
            .task(id: draft.url) { await lookUp() }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: Metrics.space4) {
            heading
            card
            if let message = draft.lengthWarning ?? failure?.message { warning(message) }
            #if os(macOS)
            keys
            #endif
        }
        .padding(.horizontal, Metrics.space8)
        .padding(.vertical, Metrics.space6)
    }

    @ViewBuilder private var sheet: some View {
        #if os(macOS)
        form.frame(width: 576)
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
            .frame(idealWidth: 600, maxWidth: 600)
            .presentationSizing(.fitted)
            .presentationBackground(Color.kk.paperRaised)
        #endif
    }

    /// The preview follows the address. Editing the words around it never restarts the lookup.
    private var heading: some View {
        let site = draft.url.map(Self.site)
        let preview = site == nil ? LinkedPage.none : page
        return SourceHeading(icon: preview.icon, symbol: hasLink ? "link" : "note.text",
                             name: site, facts: facts, tileColor: hasLink ? .kk.signalSoft : .kk.pinkSoft)
            .accessibilityAddTraits(.isHeader)
    }

    private var facts: String {
        switch draft.content {
        case .note: return isLinkView ? "Link" : "Note"
        case .multipleLinks: return "Note · Multiple links"
        case .link(_, let note):
            let kind = note == nil ? "Link" : "Link + note"
            if case .looking = page { return kind + " · Finding title…" }
            return kind
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Metrics.space2) {
                TextField("Title", text: title, prompt: Text("Title").foregroundStyle(Color.kk.inkMuted))
                    .textFieldStyle(.plain)
                    .font(.kk.title)
                    .foregroundStyle(Color.kk.inkMuted)
                    .help(title.wrappedValue)
                    .onSubmit { isTyping = true }
                titleRule
                editor
            }
            .padding(Metrics.space4)
            .foregroundStyle(Color.kk.ink)
            .disabled(failure?.saved != nil)
            ListRow(lists: library.manualLists, choice: $list)
                .padding(Metrics.space4)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { stubHeight = $0 }
                .overlay(alignment: .top) {
                    DottedRule(.sub).padding(.horizontal, Metrics.space3).offset(y: -Dots.sub.dotSize / 2)
                }
        }
        .background { ObjectSurface(BookmarkPaper(ticket: TicketShape(stubWidth: stubHeight))) }
        .disabled(saving)
    }

    private var titleRule: some View {
        Color.kk.hairline.frame(height: 1)
            .overlay(alignment: .leading) {
                (hasLink ? Color.kk.signal : Color.kk.pink)
                    .frame(width: Metrics.space12, height: 3)
            }
    }

    private var editor: some View {
        let font = isLinkView ? Font.kk.readingTitle : Font.kk.reading
        let lineHeight = isLinkView ? pitch * 1.5 : pitch
        return TextEditor(text: $draft.text)
            .font(font)
            .lineHeight(.exact(points: lineHeight))
            .scrollContentBackground(.hidden)
            .focused($isTyping)
            .accessibilityLabel("Bookmark text")
            .background {
                if !isLinkView { EditorRules(pitch: pitch) }
            }
            .overlay(alignment: .topLeading) {
                if draft.text.isEmpty {
                    Text("Paste a link or write a note…")
                        .font(font)
                        .lineHeight(.exact(points: lineHeight))
                        .foregroundStyle(Color.kk.inkMuted)
                        // The text container insets its first glyph by 5 points.
                        .padding(.horizontal, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(.top, pitch / 4)
            .frame(height: 320)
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

    private var keys: some View {
        HStack(spacing: Metrics.space3) {
            Spacer()
            Button(failure?.saved == nil ? "Cancel" : "Close", role: .cancel) { dismiss() }
                .buttonStyle(KeyButtonStyle())
                .keyboardShortcut(.cancelAction)
                .disabled(saving)
            Button(saveLabel, action: save)
                .buttonStyle(KeyButtonStyle(prominent: true))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSave)
        }
    }

    private var saveLabel: String {
        if saving { return "Saving…" }
        if failure?.saved != nil { return "Retry" }
        if draft.text.nonBlank == nil { return "Save" }
        if case .link(_, .some) = draft.content { return "Save link + note" }
        return draft.url == nil ? "Save note" : "Save link"
    }

    private func save() {
        guard canSave else { return }
        saving = true
        Task {
            do throws(AddFailure) {
                if let failure, failure.saved != nil {
                    try await library.retry(failure, to: list)
                } else {
                    failure = nil
                    try await library.add(draft, to: list)
                }
                dismiss()
            } catch {
                failure = error
                AccessibilityNotification.Announcement(error.message).post()
                isTyping = error.saved == nil
            }
            saving = false
        }
    }

    /// A new address starts a fresh lookup. Editing the note around the same address keeps the title.
    private func lookUp() async {
        if draft.title == "" { draft.title = nil }
        guard let url = draft.url else { return page = .none }
        page = .looking
        // Typing passes through addresses of other sites, which are not to be asked.
        if !isPasted, (try? await Task.sleep(for: .milliseconds(900))) == nil { return }
        let found = await LinkedPage.found(url, by: linkDetails, papers: library.papers)
        if !Task.isCancelled, draft.url == url { page = found }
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

/// Turn the ticket's stub down to meet the list row, keeping the paper's lip along the bottom.
private struct BookmarkPaper: InsettableShape {
    let ticket: TicketShape

    func inset(by amount: CGFloat) -> Self {
        Self(ticket: ticket.inset(by: amount))
    }

    func path(in rect: CGRect) -> Path {
        let sideways = CGRect(x: 0, y: 0, width: rect.height, height: rect.width)
        return ticket.path(in: sideways).applying(CGAffineTransform(a: 0, b: 1, c: -1, d: 0,
                                                                    tx: rect.maxX, ty: rect.minY))
    }
}

/// A fact whose value is a key, as a tag is. It opens the system's menu.
private struct ListRow: View {
    let lists: [(list: BookmarkList, depth: Int)]
    @Binding var choice: BookmarkList.ID?

    var body: some View {
        let chosen = lists.first { $0.list.id == choice }?.list
        HStack(spacing: Metrics.space3) {
            Label("List", systemImage: "folder")
                .font(.kk.kicker)
                .textCase(.uppercase)
                .tracking(0.88)
                .foregroundStyle(Color.kk.greenInk)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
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
        }
    }

    /// Indented as the sidebar nests it.
    private func name(of list: BookmarkList, depth: Int) -> String {
        String(repeating: "\u{2003}", count: depth) + (list.emoji.map { "\($0) " } ?? "") + list.name
    }
}

// MARK: Menu command

extension FocusedValues {
    @Entry var addingBookmark: Binding<Bool>?
}

struct AddBookmarkCommands: Commands {
    @FocusedValue(\.addingBookmark) private var addingBookmark

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Bookmark…") { addingBookmark?.wrappedValue = true }
                .keyboardShortcut("n")
                .disabled(addingBookmark == nil)
        }
    }
}

#Preview("New bookmark") {
    Loaded { AddBookmarkSheet(library: $0) }
}
#Preview("Link with a note, dark") {
    Loaded { AddBookmarkSheet(library: $0, text: "example.com/page\nRead the methods again.") }
        .environment(\.linkDetails, PreviewDetails(title: "Notes on a quieter interface"))
        .preferredColorScheme(.dark)
}
#Preview("Multiple links") {
    Loaded { AddBookmarkSheet(library: $0, text: "Compare these papers\nexample.com/a\nexample.com/b") }
}
