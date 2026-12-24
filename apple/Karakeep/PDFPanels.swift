import KarakeepKit
import SwiftUI

// What floats over and under the pages.

/// The toolbar beside the selected text.
struct SelectionOverlay: View {
    let reader: PDFReader
    let topInset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let box = reader.hasNoText || reader.openID != nil ? nil : reader.selectionBox
        BesideSelection(selection: box ?? .zero, topInset: topInset) {
            if box != nil {
                SelectionToolbar(highlight: { reader.highlightSelection($0) },
                                 note: { reader.highlightSelection(note: true) })
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: box == nil)
    }
}

/// Centred above the selection, below it if there is no room, and never off the sides.
struct BesideSelection: Layout {
    let selection: CGRect
    let topInset: CGFloat

    static func origin(of size: CGSize, selection: CGRect, in pane: CGSize, topInset: CGFloat) -> CGPoint {
        let gap = Metrics.space2
        let x = max(gap, min(selection.midX - size.width / 2, pane.width - size.width - gap))
        var y = selection.minY - gap - size.height
        if y < topInset + Metrics.space1 { y = selection.maxY + gap }
        return CGPoint(x: x, y: max(topInset + Metrics.space1, min(y, pane.height - size.height - gap)))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let origin = Self.origin(of: size, selection: selection, in: bounds.size, topInset: topInset)
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }
}

/// The guide's selection toolbar: four swatches and Note.
struct SelectionToolbar: View {
    let highlight: (HighlightColor) -> Void
    let note: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusMd)
        HStack(spacing: Metrics.space2) {
            ForEach(HighlightColor.allCases, id: \.self) { color in
                Swatch(color: color, label: "Highlight in \(color.rawValue)") { highlight(color) }
            }
            Color.kk.hairline.frame(width: 1, height: 20)
            Button("Note", action: note)
                .buttonStyle(KeyButtonStyle())
                .controlSize(.small)
                .accessibilityLabel("Add note")
        }
        .padding(.horizontal, Metrics.space2)
        .padding(.vertical, 6)
        .background(Color.kk.paperRaised, in: shape)
        .overlay { shape.strokeBorder(Color.kk.hairline, lineWidth: 1) }
        // The guide's `float`: the one soft shadow.
        .shadow(color: Color.kk.keyEdge, radius: 0, y: 1)
        .shadow(color: .black.opacity(0.16), radius: 14, y: 10)
        .fixedSize()
    }
}

/// A round key of one of the four colours.
struct Swatch: View {
    let color: HighlightColor
    let label: String
    var chosen = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Self.shade(color))
                .overlay { Circle().strokeBorder(Color.kk.hairline, lineWidth: 1) }
                .frame(width: 18, height: 18)
                .padding(3)
                .overlay { if chosen { Circle().strokeBorder(Color.kk.ink, lineWidth: 2) } }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// The page's colour in both themes, so the key matches the mark.
    static func shade(_ color: HighlightColor) -> Color {
        let value = Palette.tokens["mark-\(color.rawValue)"].flatMap { Palette.parse($0.light) }
        guard let value else { return .clear }
        return Color(.sRGB, red: value.red / 255, green: value.green / 255, blue: value.blue / 255)
    }
}

/// A highlight's colours, note and Delete.
struct NotePopover: View {
    @Bindable var reader: PDFReader
    @FocusState private var typing: Bool

    var body: some View {
        if let mark = reader.openMark {
            VStack(alignment: .leading, spacing: Metrics.space3) {
                HStack(spacing: Metrics.space2) {
                    ForEach(HighlightColor.allCases, id: \.self) { color in
                        Swatch(color: color, label: color.rawValue.capitalized, chosen: mark.color == color) {
                            reader.setColor(color, of: mark.id)
                        }
                    }
                    Spacer()
                    Button("Delete", systemImage: "trash", role: .destructive) { reader.delete(mark.id) }
                }
                TextEditor(text: $reader.draft)
                    .font(.kk.reading)
                    .focused($typing)
                    .scrollContentBackground(.hidden)
                    .padding(Metrics.space1)
                    .frame(height: 120)
                    .background(Color.kk.paperSunk, in: RoundedRectangle(cornerRadius: Metrics.radiusSm))
                    .overlay(alignment: .topLeading) {
                        if reader.draft.isEmpty {
                            Text("Add a note")
                                .font(.kk.reading)
                                .foregroundStyle(Color.kk.inkMuted)
                                .padding(.horizontal, Metrics.space2)
                                .padding(.vertical, Metrics.space1)
                                .allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel("Note")
                if let failure = mark.failure {
                    FailureLine(failure: failure, retry: {
                        // With the text as it now is.
                        reader.saveNote()
                        reader.retry(mark.id)
                    }, discard: { reader.discard(mark.id) })
                }
                HStack {
                    Spacer()
                    Button("Save") { reader.saveNote() }
                        .keyboardShortcut(.return, modifiers: .command)
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(Metrics.space4)
            .frame(width: 300)
            // Escape reaches this before the text field, and leaves the note as it was.
            .background {
                Button("Discard changes") { reader.closeNote(save: false) }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
            .onAppear { typing = true }
        }
    }
}

/// What wasn't saved, and the two ways on.
private struct FailureLine: View {
    let failure: PDFReader.Failure
    let retry: () -> Void
    let discard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space2) {
            Text(failure.message)
                .font(.kk.callout)
                .foregroundStyle(Color.kk.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Metrics.space2) {
                Button("Try again", action: retry)
                Button("Discard", action: discard)
            }
            .controlSize(.small)
        }
    }
}

extension PDFReader.Failure {
    var message: String {
        switch self {
        case .create(let error): "This highlight wasn't saved. \(error.message)"
        case .edit(_, let error): "Your change wasn't saved. \(error.message)"
        case .delete(let error): "This highlight wasn't deleted. \(error.message)"
        }
    }
}

/// Under the pages: what the reader should know about the highlights.
struct PDFStrip: View {
    let reader: PDFReader
    @State private var listShown = false

    var body: some View {
        let failed = reader.failed
        let unplaced = reader.unplaced
        VStack(alignment: .leading, spacing: Metrics.space2) {
            if reader.hasNoText { line("This PDF has no text, so it can't be highlighted.") }
            if let error = reader.highlightsFailure {
                HStack(spacing: Metrics.space3) {
                    line("Couldn't load your highlights. \(error.message)")
                    Button("Try again") { reader.loadHighlights() }
                        .controlSize(.small)
                }
            }
            // One at a time: the next appears when this one is dealt with.
            if let mark = failed.first, let failure = mark.failure {
                HStack(spacing: Metrics.space3) {
                    line(failed.count > 1 ? "\(failure.message) (1 of \(failed.count))" : failure.message)
                    Button("Try again") { reader.retry(mark.id) }
                    Button("Discard") { reader.discard(mark.id) }
                }
                .controlSize(.small)
            }
            if !unplaced.isEmpty {
                let count = unplaced.count
                Button(count == 1 ? "1 highlight couldn't be placed" : "\(count) highlights couldn't be placed") {
                    listShown = true
                }
                .buttonStyle(.link)
                .popover(isPresented: $listShown, arrowEdge: .top) { UnplacedList(marks: unplaced) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Metrics.space4)
        .padding(.vertical, reader.hasNoText || reader.highlightsFailure != nil || !failed.isEmpty || !unplaced.isEmpty
            ? Metrics.space2 : 0)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.kk.callout)
            .foregroundStyle(Color.kk.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The quotes and notes of highlights whose words aren't in this file.
struct UnplacedList: View {
    let marks: [PDFReader.Mark]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.space4) {
                ForEach(marks) { mark in
                    HStack(alignment: .firstTextBaseline, spacing: Metrics.space2) {
                        Circle()
                            .fill(Swatch.shade(mark.color))
                            .frame(width: 8, height: 8)
                            .accessibilityLabel(mark.color.rawValue.capitalized)
                        VStack(alignment: .leading, spacing: Metrics.space1) {
                            Text(verbatim: mark.text?.nonBlank ?? "No quote was saved.")
                                .font(.kk.reading)
                                .foregroundStyle(Color.kk.ink)
                            if let note = mark.note {
                                Text(verbatim: note)
                                    .font(.kk.callout)
                                    .foregroundStyle(Color.kk.inkMuted)
                            }
                        }
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(Metrics.space4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 320)
        .frame(maxHeight: 360)
        .fixedSize(horizontal: false, vertical: true)
    }
}
