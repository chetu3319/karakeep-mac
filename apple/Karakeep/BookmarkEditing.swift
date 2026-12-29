import KarakeepKit
import SwiftUI

extension EnvironmentValues {
    /// Moves the Details page.
    @Entry var detailScroll: ScrollViewProxy?
}

/// The reader's own note on a bookmark, written where it is read.
struct BookmarkNote: View {
    let bookmark: Bookmark
    let library: Library
    /// What is being written, while it is.
    @State private var draft: String?
    @FocusState private var isTyping: Bool
    @State private var height: CGFloat = 0
    #if os(macOS)
    private static let heights: ClosedRange<CGFloat> = 96...420
    #else
    /// So that it and its keys fit above the keyboard in landscape.
    private static let heights: ClosedRange<CGFloat> = 96...240
    #endif

    private var note: String? { bookmark.note?.nonBlank }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space3) {
            if draft != nil {
                // Read afresh each time: a copy would be a keystroke behind, and put it back over what is typed.
                NoteField(text: Binding(get: { draft ?? "" }, set: { if draft != nil { draft = $0 } }), font: .kk.reading, heights: Self.heights,
                          inset: (Metrics.space3, Metrics.space3), isTyping: $isTyping)
                    .onAppear { isTyping = true }
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
                EditKeys(id: "note keys", isTyping: isTyping, fieldHeight: height, takesKeys: isTyping, cancel: { draft = nil }, save: save)
            } else {
                if let note { ReadingText(text: note) }
                Button(note == nil ? "Add a note" : "Edit note", systemImage: note == nil ? "plus" : "pencil") {
                    draft = note ?? ""
                }
                .buttonStyle(KeyButtonStyle())
            }
        }
        .controlSize(.small)
        .labelIconToTitleSpacing(Metrics.space1)
        // One the server refused is open again, as it was written.
        .onChange(of: library.unsavedNote(of: bookmark.id), initial: true) { if let unsaved = $1 { draft = unsaved } }
        // Going to another bookmark or to the page keeps what was written, as a highlight's note does.
        .onDisappear(perform: save)
    }

    private func save() {
        guard let draft else { return }
        self.draft = nil
        Task { await library.setNote(bookmark, draft) }
    }
}

/// Cancel and Save, under what is being written on the Details page.
struct EditKeys: View {
    /// Tells them from any others open on the page.
    let id: String
    let isTyping: Bool
    /// How tall what is over them has grown.
    let fieldHeight: CGFloat
    var canSave = true
    /// Escape and ⌘Return are for the one being typed in, when others can be open too.
    var takesKeys = true
    let cancel: () -> Void
    let save: () -> Void
    @Environment(\.detailScroll) private var scroll

    var body: some View {
        HStack(spacing: Metrics.space2) {
            Button("Cancel", role: .cancel, action: cancel)
                .keyboardShortcut(takesKeys ? .cancelAction : nil)
                .buttonStyle(KeyButtonStyle())
            Button("Save", action: save)
                .keyboardShortcut(takesKeys ? KeyboardShortcut(.return, modifiers: .command) : nil)
                .buttonStyle(KeyButtonStyle(prominent: true))
                .disabled(!canSave)
        }
        .controlSize(.small)
        .id(id)
        #if os(iOS)
        // The system keeps the line being typed above the keyboard, but not the keys under it.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
            withAnimation { show() }
        }
        .onChange(of: fieldHeight) { show() }
        #endif
    }

    #if os(iOS)
    private func show() {
        if isTyping { scroll?.scrollTo(id, anchor: .bottom) }
    }
    #endif
}

/// A note's card while it is being changed: its title and text, on the same ruled paper.
struct NoteCardEditor: View {
    let bookmark: Bookmark
    let library: Library
    @Binding var isEditing: Bool
    /// What is being written, until it is saved or given up.
    @State private var draft: NoteText?
    @State private var height: CGFloat = 0
    @FocusState private var isTyping: Bool
    #if os(macOS)
    private static let heights: ClosedRange<CGFloat> = 144...480
    #else
    /// So that it and its keys fit above the keyboard in landscape.
    private static let heights: ClosedRange<CGFloat> = 96...240
    #endif

    init(bookmark: Bookmark, library: Library, isEditing: Binding<Bool>) {
        self.bookmark = bookmark
        self.library = library
        _isEditing = isEditing
        // One the server refused is as it was written.
        _draft = State(initialValue: library.unsavedText(of: bookmark.id) ?? NoteText(bookmark))
    }

    var body: some View {
        let warning = draft.flatMap { BookmarkDraft.lengthWarning(title: $0.title, text: $0.text) }
        VStack(alignment: .leading, spacing: Metrics.space3) {
            BookmarkFields(title: field(\.title), text: field(\.text), prompt: "Write a note…", heights: Self.heights, isTyping: $isTyping)
                .padding(Metrics.space4)
                .background { ObjectSurface(RoundedRectangle(cornerRadius: Metrics.radiusMd)) }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
            if let warning { WarningLine(message: warning) }
            EditKeys(id: "card keys", isTyping: isTyping, fieldHeight: height, canSave: warning == nil && draft?.text.nonBlank != nil, cancel: cancel) {
                save()
                isEditing = false
            }
        }
        .onAppear { isTyping = true }
        // Going to another bookmark keeps what was written, as a bookmark's note does.
        .onDisappear(perform: save)
    }

    /// Read afresh each time: a copy would be a keystroke behind, and put it back over what is typed.
    private func field(_ part: WritableKeyPath<NoteText, String>) -> Binding<String> {
        Binding(get: { draft?[keyPath: part] ?? "" }, set: { draft?[keyPath: part] = $0 })
    }

    private func cancel() {
        draft = nil
        library.discardUnsavedText(of: bookmark.id)
        isEditing = false
    }

    private func save() {
        guard let draft else { return }
        self.draft = nil
        Task { await library.setText(bookmark, draft) }
    }
}

/// What is highlighted on the page or in the PDF, in reading order, with the notes open to change.
struct BookmarkHighlights: View {
    let keeper: HighlightKeeper

    var body: some View {
        if keeper.marks.isEmpty, keeper.highlightsFailure != nil {
            FlowLayout(spacing: Metrics.space2) {
                Text("Couldn't load this bookmark's highlights.")
                    .font(.kk.callout)
                    .foregroundStyle(Color.kk.inkMuted)
                Button("Try again") { keeper.loadHighlights() }
                    .buttonStyle(KeyButtonStyle())
                    .controlSize(.small)
            }
        }
        VStack(alignment: .leading, spacing: Metrics.space6) {
            ForEach(keeper.marks.sorted { ($0.start ?? .max) < ($1.start ?? .max) }) { HighlightNote(mark: $0, keeper: keeper) }
        }
    }
}

private extension HighlightKeeper.Mark {
    var start: Int? { stored?.startOffset ?? quote?.startOffset }
}

/// A quote beside a bar of its colour, and the note on it. The note is written here and not in the keeper's own draft, which
/// belongs to the page behind.
private struct HighlightNote: View {
    let mark: HighlightKeeper.Mark
    let keeper: HighlightKeeper
    @State private var draft: String?
    @State private var height: CGFloat = 0
    @FocusState private var isTyping: Bool

    var body: some View {
        let note = keeper.cardNote(of: mark)?.nonBlank
        VStack(alignment: .leading, spacing: Metrics.space3) {
            Text(verbatim: mark.text.map(HighlightRow.oneLine)?.nonBlank ?? "No quote was saved.")
                .font(.kk.reading)
                .foregroundStyle(Color.kk.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if draft != nil {
                NoteField(text: Binding(get: { draft ?? "" }, set: { if draft != nil { draft = $0 } }), isTyping: $isTyping)
                    .onAppear { isTyping = true }
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
                EditKeys(id: mark.id, isTyping: isTyping, fieldHeight: height, takesKeys: isTyping, cancel: { draft = nil }, save: save)
            } else {
                if let note {
                    Text(verbatim: note)
                        .font(.kk.callout)
                        .foregroundStyle(Color.kk.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let failure = mark.failure {
                    FailureLine(failure: failure, retry: { keeper.retry(mark.id) }, discard: { keeper.discard(mark.id) })
                }
                Button(note == nil ? "Add a note" : "Edit note", systemImage: note == nil ? "plus" : "pencil") { draft = note ?? "" }
                    .buttonStyle(KeyButtonStyle())
                    .controlSize(.small)
                    .labelIconToTitleSpacing(Metrics.space1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 4 + Metrics.space3)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Swatch.shade(mark.color))
                .frame(width: 4)
                .accessibilityLabel("\(mark.color.rawValue.capitalized) highlight")
        }
        // Leaving keeps what was written, as a bookmark's note does.
        .onDisappear(perform: save)
    }

    private func save() {
        guard let draft else { return }
        self.draft = nil
        keeper.setNote(draft, of: mark.id)
    }
}

/// Keys that lead to the tags' bookmarks, then one to change them.
struct BookmarkTags: View {
    let bookmark: Bookmark
    let library: Library
    @State private var isChoosing = false

    var body: some View {
        FlowLayout(spacing: Metrics.space2) {
            ForEach(bookmark.tags, id: \.id) { tag in
                Button {
                    library.showTag(id: tag.id)
                } label: {
                    HStack(spacing: Metrics.space1) {
                        TagDot(tag: tag)
                        Text(tag.name).lineLimit(1)
                    }
                }
                .help(tag.name)
                #if os(iOS)
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Metrics.radiusSm))
                #endif
                .contextMenu {
                    Button("Remove Tag", systemImage: "minus.circle") { Task { await library.removeTag(tag, from: bookmark) } }
                }
            }
            Button("Add tag", systemImage: "plus") { isChoosing = true }
                .popover(isPresented: $isChoosing, arrowEdge: .bottom) {
                    TagChooser(bookmark: bookmark, library: library)
                        .presentationCompactAdaptation(.popover)
                }
        }
        .buttonStyle(KeyButtonStyle())
        .controlSize(.small)
        .labelIconToTitleSpacing(Metrics.space1)
    }
}

private struct TagDot: View {
    let tag: TagRef

    var body: some View {
        Circle()
            // Its colour comes with its id.
            .fill(tag.isUnsaved ? Color.kk.inkMuted : TagColor.forTag(id: tag.id).color)
            .frame(width: 6, height: 6)
            .accessibilityHidden(true)
    }
}

/// Keys that lead to the lists the bookmark is in, then a menu to change them.
struct BookmarkLists: View {
    let bookmark: Bookmark
    let library: Library
    @State private var hasFailed = false
    @State private var attempt = 0

    private var ids: Set<BookmarkList.ID>? { library.listIDs(of: bookmark.id) }

    var body: some View {
        FlowLayout(spacing: Metrics.space2) {
            if let ids {
                ForEach(library.allLists.filter { ids.contains($0.list.id) }, id: \.list.id) { entry in
                    Button {
                        library.selection = .list(entry.list.id)
                    } label: {
                        HStack(spacing: Metrics.space1) {
                            if let emoji = entry.list.emoji { Text(emoji) } else { Image(systemName: "list.bullet") }
                            Text(entry.list.name).lineLimit(1)
                        }
                    }
                    .help(entry.list.name)
                }
                chooser(ids)
            } else if hasFailed {
                Text("Couldn't load this bookmark's lists.")
                    .font(.kk.callout)
                    .foregroundStyle(Color.kk.inkMuted)
                Button("Try again") { attempt += 1 }
            } else {
                chooser([]).disabled(true)
            }
        }
        .buttonStyle(KeyButtonStyle())
        .controlSize(.small)
        .labelIconToTitleSpacing(Metrics.space1)
        .task(id: attempt) {
            hasFailed = false
            do throws(KarakeepError) {
                try await library.loadLists(of: bookmark.id)
            } catch {
                if !Task.isCancelled { hasFailed = true }
            }
        }
    }

    private func chooser(_ ids: Set<BookmarkList.ID>) -> some View {
        Menu {
            ForEach(library.manualLists, id: \.list.id) { entry in
                Toggle(entry.list.menuName(depth: entry.depth), isOn: Binding {
                    ids.contains(entry.list.id)
                } set: { isIn in
                    Task { await library.set(bookmark, in: entry.list, isIn) }
                })
            }
        } label: {
            Label("Add to list", systemImage: "plus")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
    }
}

/// Finds a tag by its name, or makes one. It stays open, so that several can be chosen.
struct TagChooser: View {
    let bookmark: Bookmark
    let library: Library
    @State private var text = ""
    /// Those the bookmark had on opening are first, and stay there while they are changed.
    @State private var first: Set<KarakeepKit.Tag.ID> = []
    @State private var marked: TagOption.ID?
    @FocusState private var isTyping: Bool

    var body: some View {
        let options = TagOption.options(for: text, among: tags, first: first)
        let current = options.first { $0.id == marked } ?? (text.isEmpty ? nil : options.first)
        VStack(spacing: 0) {
            TextField("Find or make a tag", text: $text)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .focused($isTyping)
                .onSubmit { if let current { choose(current) } }
                .onKeyPress(.downArrow) { move(1, from: current, in: options) }
                .onKeyPress(.upArrow) { move(-1, from: current, in: options) }
                .padding(Metrics.space3)
            Divider()
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(options) { row($0, isCurrent: $0.id == current?.id) }
                    }
                    .padding(Metrics.space1)
                }
                .onChange(of: marked) { if let marked = $1 { scroll.scrollTo(marked) } }
            }
        }
        // Lower where the iPad's keyboard leaves less room.
        .frame(width: Self.size.width)
        .frame(minHeight: 160, idealHeight: Self.size.height, maxHeight: Self.size.height)
        .onChange(of: text) { marked = nil }
        .onAppear {
            first = Set(bookmark.tags.map(\.id))
            isTyping = true
        }
    }

    #if os(macOS)
    private static let size = CGSize(width: 260, height: 300)
    private static let rowHeight: CGFloat = 26
    #else
    private static let size = CGSize(width: 320, height: 360)
    private static let rowHeight: CGFloat = 44
    #endif

    /// With any just made here, which the library has yet to hear of.
    private var tags: [KarakeepKit.Tag] {
        library.tags + bookmark.tags.filter { tag in !library.tags.contains { $0.id == tag.id || $0.name == tag.name } }
            .map { KarakeepKit.Tag(id: $0.id, name: $0.name) }
    }

    private func has(_ option: TagOption) -> Bool {
        bookmark.tags.contains { $0.id == option.tag.id || $0.name == option.tag.name }
    }

    private func row(_ option: TagOption, isCurrent: Bool) -> some View {
        Button {
            if has(option), let tag = bookmark.tags.first(where: { $0.name == option.tag.name }) {
                Task { await library.removeTag(tag, from: bookmark) }
            } else {
                choose(option)
            }
        } label: {
            HStack(spacing: Metrics.space2) {
                Image(systemName: option.isNew ? "plus" : "checkmark")
                    .opacity(option.isNew || has(option) ? 1 : 0)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                if !option.isNew { TagDot(tag: option.tag) }
                Text(option.isNew ? "New tag “\(option.tag.name)”" : option.tag.name)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let count = option.count {
                    Text(count, format: .number)
                        .font(.kk.numeral)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(count) bookmarks")
                }
            }
            .padding(.horizontal, Metrics.space2)
            .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
            .background(isCurrent ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Metrics.radiusSm))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(has(option) ? .isSelected : [])
        .id(option.id)
    }

    /// Return and a new tag only ever add, so that a tag typed twice isn't taken away.
    private func choose(_ option: TagOption) {
        text = ""
        isTyping = true
        guard !has(option) else { return }
        first.insert(option.tag.id)
        Task { await library.addTag(option.tag, to: bookmark) }
    }

    private func move(_ step: Int, from current: TagOption?, in options: [TagOption]) -> KeyPress.Result {
        let place = current.flatMap { current in options.firstIndex { $0.id == current.id } } ?? (step > 0 ? -1 : options.count)
        if options.indices.contains(place + step) { marked = options[place + step].id }
        return .handled
    }
}

/// A row of the chooser.
struct TagOption: Identifiable, Equatable {
    let tag: TagRef
    var count: Int?
    var isNew = false
    var id: String { tag.id }

    /// All of them, `first` ones first, until something is typed. Then the ones it is in: the tag of that name, those that start
    /// with it, a new one, and the rest. So Return takes the likeliest.
    static func options(for text: String, among tags: [KarakeepKit.Tag], first: Set<KarakeepKit.Tag.ID>) -> [TagOption] {
        func option(_ tag: KarakeepKit.Tag) -> TagOption { TagOption(tag: TagRef(id: tag.id, name: tag.name), count: tag.numBookmarks) }
        guard let new = TagRef(named: text) else {
            return tags.filter { first.contains($0.id) }.map(option) + tags.filter { !first.contains($0.id) }.map(option)
        }
        func matches(_ options: String.CompareOptions) -> (KarakeepKit.Tag) -> Bool {
            { $0.name.range(of: new.name, options: options.union([.caseInsensitive, .diacriticInsensitive])) != nil }
        }
        let same = tags.filter { $0.name.compare(new.name, options: .caseInsensitive) == .orderedSame }
        let others = tags.filter { !same.contains($0) }
        let starting = others.filter(matches(.anchored))
        let containing = others.filter(matches([])).filter { !starting.contains($0) }
        return same.map(option) + starting.map(option) + (same.isEmpty ? [TagOption(tag: new, isNew: true)] : []) + containing.map(option)
    }
}

/// Says what could not be done to a bookmark. On the window, as the list may be put away.
struct ActionFailures: ViewModifier {
    @Bindable var library: Library

    func body(content: Content) -> some View {
        content.alert(library.actionFailure?.heading ?? "", isPresented: Binding(
            get: { library.actionFailure != nil }, set: { if !$0 { library.actionFailure = nil } }
        )) {
        } message: {
            Text(library.actionFailure?.message ?? "")
        }
    }
}

#Preview("Tag chooser") {
    Loaded { TagChooser(bookmark: PreviewBookmarks.everything, library: $0) }
}
