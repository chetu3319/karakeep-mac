import KarakeepKit
import SwiftUI

/// A link, and the list to put it in.
struct AddLinkSheet: View {
    let library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var list: BookmarkList.ID?
    @State private var failure: AddFailure?
    /// The request under way.
    @State private var adding: Task<Void, Never>?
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

    private var url: URL? { LinkAddress.url(from: text) }
    private var isAdding: Bool { adding != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space4) {
            Text("Add a link")
                .font(.kk.title)
                .foregroundStyle(Color.kk.ink)
                .accessibilityAddTraits(.isHeader)

            Grid(alignment: .leading, horizontalSpacing: Metrics.space4, verticalSpacing: Metrics.space3) {
                GridRow {
                    label("Link")
                    TextField("Link", text: $text, prompt: Text(verbatim: "https://example.com/page"))
                        .labelsHidden()
                        .textContentType(.URL)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                        .focused($isTyping)
                        .onSubmit(add)
                }
                GridRow {
                    label("List")
                    Picker("List", selection: $list) {
                        Text("None").tag(BookmarkList.ID?.none)
                        ForEach(library.manualLists, id: \.list.id) { entry in
                            Text(name(of: entry.list, depth: entry.depth)).tag(BookmarkList.ID?.some(entry.list.id))
                        }
                    }
                    .labelsHidden()
                }
            }
            .disabled(isAdding)

            if let failure {
                HStack(alignment: .firstTextBaseline, spacing: Metrics.space2) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(failure.message)
                        .foregroundStyle(Color.kk.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.kk.callout)
                .accessibilityElement(children: .combine)
            }

            HStack(spacing: Metrics.space2) {
                Spacer()
                Button("Cancel", role: .cancel) {
                    adding?.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button(action: add) {
                    if isAdding {
                        ProgressView().controlSize(.small)
                            .accessibilityLabel("Adding")
                    } else {
                        Text("Add")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.kk.signal)
                .keyboardShortcut(.defaultAction)
                .disabled(url == nil || isAdding)
            }
        }
        .padding(Metrics.space6)
        .frame(width: 440)
        .background(Color.kk.paper)
        .onAppear { isTyping = true }
        .onDisappear { adding?.cancel() }
    }

    private func add() {
        guard let url, !isAdding else { return }
        failure = nil
        adding = Task {
            do throws(AddFailure) {
                try await library.add(url, to: list)
                if !Task.isCancelled { dismiss() }
            } catch {
                if !Task.isCancelled {
                    failure = error
                    AccessibilityNotification.Announcement(error.message).post()
                }
            }
            adding = nil
            isTyping = true
        }
    }

    /// Indented as the sidebar nests it.
    private func name(of list: BookmarkList, depth: Int) -> String {
        String(repeating: "\u{2003}", count: depth) + (list.emoji.map { "\($0) " } ?? "") + list.name
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.kk.kicker)
            .textCase(.uppercase)
            .tracking(0.88)
            .foregroundStyle(Color.kk.inkMuted)
            .gridColumnAlignment(.leading)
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
    Loaded { AddLinkSheet(library: $0, text: "example.com/page") }.preferredColorScheme(.dark)
}
#Preview("Add link, error") {
    Loaded { AddLinkSheet(library: $0, text: "example.com/page", failure: .link(.unreachable)) }
}
