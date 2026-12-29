import KarakeepKit
import SwiftUI

// What floats over and under the pages.

/// The toolbar beside the selected text.
struct SelectionOverlay: View {
    let reader: HighlightKeeper
    let topInset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let box = reader.hasNoText || reader.openID != nil ? nil : reader.selectionBox
        BesideSelection(selection: box ?? .zero, topInset: topInset) {
            if box != nil {
                SelectionToolbar(highlight: { reader.highlightSelection($0) },
                                 note: { reader.highlightSelection(note: true) },
                                 explain: (reader as? PDFReader).map { pdf in { pdf.explainSelection() } })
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

/// The guide's selection toolbar: four swatches, Note, and in a PDF Explain.
struct SelectionToolbar: View {
    let highlight: (HighlightColor) -> Void
    let note: () -> Void
    var explain: (() -> Void)?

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
            if let explain {
                Color.kk.hairline.frame(width: 1, height: 20)
                AIKicker()
                    .accessibilityHidden(true)
                Button("Explain", action: explain)
                    .buttonStyle(KeyButtonStyle())
                    .controlSize(.small)
            }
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

    #if os(macOS)
    static let gap = Metrics.space1
    private static let size: CGFloat = 18
    static let slack: CGFloat = 0
    #else
    static let gap: CGFloat = 0
    private static let size: CGFloat = 26
    /// Around the ring, to make 44 for a finger.
    static let slack: CGFloat = 6
    #endif

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Self.shade(color))
                .overlay { Circle().strokeBorder(Color.kk.hairline, lineWidth: 1) }
                .frame(width: Self.size, height: Self.size)
                .padding(3)
                .overlay { if chosen { Circle().strokeBorder(Color.kk.ink, lineWidth: 2) } }
                .padding(Self.slack)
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

/// What wasn't saved, and the two ways on.
struct FailureLine: View {
    let failure: HighlightKeeper.Failure
    let retry: () -> Void
    let discard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space2) {
            Text(failure.message)
                .font(.kk.callout)
                .foregroundStyle(Color.kk.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Metrics.space2) {
                Button("Discard", action: discard)
                Button("Try again", action: retry)
            }
            .buttonStyle(KeyButtonStyle())
            .controlSize(.small)
        }
    }
}

extension HighlightKeeper.Failure {
    var message: String {
        switch self {
        case .create(let error): "This highlight wasn't saved. \(error.message)"
        case .edit(_, let error): "Your change wasn't saved. \(error.message)"
        case .delete(let error): "This highlight wasn't deleted. \(error.message)"
        }
    }
}

/// Under the pages: what the reader should know about the highlights.
struct HighlightStrip: View {
    let reader: HighlightKeeper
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
                        .buttonStyle(KeyButtonStyle())
                        .controlSize(.small)
                }
            }
            if reader.isSoughtMissing { line("That highlight couldn't be found on this page. The page may have changed.") }
            // One at a time: the next appears when this one is dealt with.
            if let mark = failed.first, let failure = mark.failure {
                HStack(spacing: Metrics.space3) {
                    line(failed.count > 1 ? "\(failure.message) (1 of \(failed.count))" : failure.message)
                    Button("Discard") { reader.discard(mark.id) }
                    Button("Try again") { reader.retry(mark.id) }
                }
                .buttonStyle(KeyButtonStyle())
                .controlSize(.small)
            }
            if !unplaced.isEmpty {
                let count = unplaced.count
                Button(count == 1 ? "1 highlight couldn't be placed" : "\(count) highlights couldn't be placed") {
                    reader.closeNote(save: true)
                    listShown = true
                }
                #if os(macOS)
                .buttonStyle(.link)
                #else
                .buttonStyle(KeyButtonStyle())
                .controlSize(.small)
                #endif
                .popover(isPresented: $listShown, arrowEdge: Self.listEdge) { UnplacedList(marks: unplaced) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Metrics.space4)
        .padding(.vertical, reader.hasNoText || reader.isSoughtMissing || reader.highlightsFailure != nil || !failed.isEmpty || !unplaced.isEmpty
            ? Metrics.space2 : 0)
    }

    /// Over the strip, which is at the foot of the window. On a Mac this is the side of the button, on iPad that of the list.
    #if os(macOS)
    private static let listEdge = Edge.top
    #else
    private static let listEdge = Edge.bottom
    #endif

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.kk.callout)
            .foregroundStyle(Color.kk.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The quotes and notes of highlights whose words aren't in this file.
struct UnplacedList: View {
    let marks: [HighlightKeeper.Mark]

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
