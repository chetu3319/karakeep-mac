import KarakeepKit
import SwiftUI

/// A highlight's colours, note and Delete, in the card's place.
struct NoteEditor: View {
    let reader: HighlightKeeper
    let id: HighlightKeeper.Mark.ID
    let width: CGFloat
    /// Over the page, where the card has none of the margin to itself.
    let floating: Bool
    let resized: () -> Void
    @FocusState private var typing: Bool

    var body: some View {
        if let mark = reader.marks.first(where: { $0.id == id }) {
            // Only its own note: a card on its way out must not write into the next one's.
            let text = Binding(get: { reader.openID == id ? reader.draft : mark.note ?? "" },
                               set: { if reader.openID == id { reader.draft = $0 } })
            let shape = RoundedRectangle(cornerRadius: Metrics.radiusSm)
            VStack(alignment: .leading, spacing: Metrics.space2) {
                HStack(spacing: Swatch.gap) {
                    ForEach(HighlightColor.allCases, id: \.self) { color in
                        Swatch(color: color, label: color.rawValue.capitalized, chosen: mark.color == color) {
                            reader.setColor(color, of: id)
                        }
                    }
                }
                // Their rings in line with the field under them.
                .padding(.horizontal, -Swatch.slack)
                NoteField(text: text, isTyping: $typing)
                if let failure = mark.failure {
                    FailureLine(failure: failure, retry: {
                        // With the text as it now is.
                        reader.saveNote()
                        reader.retry(id)
                    }, discard: { reader.discard(id) })
                }
                HStack {
                    Button("Delete", systemImage: "trash", role: .destructive) { reader.delete(id) }
                        .labelStyle(.iconOnly)
                        .help("Delete")
                    Spacer()
                    Button("Save") { reader.saveNote() }
                        .keyboardShortcut(.return, modifiers: .command)
                        .buttonStyle(KeyButtonStyle(prominent: true))
                }
                // Drawn here, as the toolbar's Note is.
                .buttonStyle(KeyButtonStyle())
                .controlSize(.small)
            }
            .padding(Metrics.space2)
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color.kk.paperRaised, in: shape)
            .overlay { shape.strokeBorder(Color.kk.inkMuted, lineWidth: 1) }
            // Only over the page does it float.
            .shadow(color: .black.opacity(floating ? 0.16 : 0), radius: floating ? 14 : 0, y: floating ? 10 : 0)
            // Escape reaches this before the text field, and leaves the note as it was.
            .background {
                Button("Discard changes") { reader.closeNote(save: false) }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { _ in Task { resized() } }
            .onAppear {
                #if os(macOS)
                typing = true
                #else
                // A note there is may only be there to be read, and the keyboard takes half the screen.
                typing = reader.draft.isEmpty
                #endif
            }
        }
    }
}

/// A well to write a note in. As tall as what is in it, within reason; past that it scrolls.
struct NoteField: View {
    @Binding var text: String
    var font = Font.kk.callout
    var heights: ClosedRange<CGFloat> = 56...180
    /// Around the text, and at least the 5 a text view has of its own.
    var inset = (across: Metrics.space2, down: Metrics.space1)
    let isTyping: FocusState<Bool>.Binding

    /// The iPad's editor has 8 of its own.
    #if os(macOS)
    private static let ownInset: CGFloat = 0
    #else
    private static let ownInset: CGFloat = 8
    #endif

    var body: some View {
        Text(verbatim: text + " ")
            .font(font)
            .padding(.horizontal, inset.across)
            .padding(.vertical, inset.down)
            .frame(maxWidth: .infinity, minHeight: heights.lowerBound, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .frame(maxHeight: heights.upperBound, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .overlay {
                TextEditor(text: $text)
                    .font(font)
                    .focused(isTyping)
                    .scrollContentBackground(.hidden)
                    // So that what is typed starts where "Add a note" does.
                    .padding(.horizontal, inset.across - 5)
                    .padding(.vertical, inset.down - Self.ownInset)
                    .accessibilityLabel("Note")
            }
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Add a note")
                        .font(font)
                        .foregroundStyle(Color.kk.inkMuted)
                        .padding(.horizontal, inset.across)
                        .padding(.vertical, inset.down)
                        .allowsHitTesting(false)
                }
            }
            .background(Color.kk.paperSunk, in: RoundedRectangle(cornerRadius: Metrics.radiusSm))
    }
}

/// Grows out of the dot.
struct Arriving: ViewModifier {
    let from: UnitPoint
    @State private var hasArrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(hasArrived || reduceMotion ? 1 : 0.85, anchor: from)
            .opacity(hasArrived ? 1 : 0)
            .onAppear { withAnimation(.snappy(duration: 0.18)) { hasArrived = true } }
    }
}
