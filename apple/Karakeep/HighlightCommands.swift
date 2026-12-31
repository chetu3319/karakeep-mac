#if os(macOS)
import AppKit
#endif
import KarakeepKit
import SwiftUI

/// The page or PDF on screen, and whether there is a selection to act on.
struct HighlightActions {
    let reader: HighlightKeeper
    let canHighlight: Bool
    let canExplain: Bool
    let hasContents: Bool

    @MainActor init(_ reader: HighlightKeeper) {
        self.reader = reader
        canHighlight = reader.canHighlight
        canExplain = (reader as? PDFReader)?.canExplain == true
        hasContents = (reader as? PDFReader)?.contents.sections.isEmpty == false
    }
}

extension FocusedValues {
    /// Set while a page or PDF shows.
    @Entry var highlightActions: HighlightActions?
}

/// Whether a PDF's notes are all shown, as cards beside its pages, or each behind a dot on them.
enum NotesBeside {
    static let key = "pdf.notesBeside"
    static let title = "Notes Beside the Page"
}

/// Whether a PDF's pages keep the file's colours, or take the app's.
enum OriginalPageColors {
    static let key = "pdf.originalColors"
    static let title = "Original Page Colors"
}

/// Highlight and Add Note in the Edit menu, and how a PDF is shown in the View menu.
struct HighlightCommands: Commands {
    @FocusedValue(\.highlightActions) private var actions
    @AppStorage(NotesBeside.key) private var notesBeside = false
    @AppStorage(OriginalPageColors.key) private var originalColors = false

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Highlight") { actions?.reader.highlightSelection() }
                .keyboardShortcut("h", modifiers: [.control, .command])
                .disabled(actions?.canHighlight != true)
            Button("Add Note") { actions?.reader.highlightSelection(note: true) }
                .keyboardShortcut("n", modifiers: [.control, .command])
                .disabled(actions?.canHighlight != true)
            Button("Explain") { (actions?.reader as? PDFReader)?.explainSelection() }
                .keyboardShortcut("x", modifiers: [.control, .command])
                .disabled(actions?.canExplain != true)
        }
        CommandGroup(before: .toolbar) {
            Button("Contents") { (actions?.reader as? PDFReader)?.contents.open() }
                .keyboardShortcut("c", modifiers: [.control, .command])
                .disabled(actions?.hasContents != true)
            Toggle(NotesBeside.title, isOn: $notesBeside)
                .keyboardShortcut("b", modifiers: [.control, .command])
                .disabled(!(actions?.reader is PDFReader))
            Toggle(OriginalPageColors.title, isOn: $originalColors)
                .disabled(!(actions?.reader is PDFReader))
            Divider()
        }
    }
}

#if os(macOS)
/// The same at the top of a selection's right-click menu.
@MainActor
final class HighlightMenu: NSObject {
    private let highlight: (HighlightColor, _ note: Bool) -> Void

    private let explain: (() -> Void)?

    /// `explain` only for a PDF.
    init(highlight: @escaping (HighlightColor, _ note: Bool) -> Void, explain: (() -> Void)? = nil) {
        self.highlight = highlight
        self.explain = explain
    }

    func add(to menu: NSMenu) {
        let colors = NSMenu()
        for color in HighlightColor.allCases {
            let item = NSMenuItem(title: color.rawValue.capitalized, action: #selector(highlightFromMenu), keyEquivalent: "")
            item.target = self
            item.representedObject = color.rawValue
            colors.addItem(item)
        }
        let highlight = NSMenuItem(title: "Highlight", action: nil, keyEquivalent: "")
        highlight.submenu = colors
        let note = NSMenuItem(title: "Add Note", action: #selector(noteFromMenu), keyEquivalent: "")
        note.target = self
        var items = [highlight, note]
        if explain != nil {
            items.append(NSMenuItem(title: "Explain", action: #selector(explainFromMenu), keyEquivalent: ""))
            items[2].target = self
        }
        for (index, item) in (items + [.separator()]).enumerated() { menu.insertItem(item, at: index) }
    }

    @objc private func highlightFromMenu(_ item: NSMenuItem) {
        guard let color = (item.representedObject as? String).flatMap(HighlightColor.init) else { return }
        highlight(color, false)
    }

    @objc private func noteFromMenu() { highlight(.yellow, true) }
    @objc private func explainFromMenu() { explain?() }
}
#endif
