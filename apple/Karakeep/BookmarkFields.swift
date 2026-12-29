import KarakeepKit
import SwiftUI

/// A title over ruled paper to write on. The sheet for a new bookmark and a saved note's card are both filled in here.
struct BookmarkFields: View {
    @Binding var title: String
    @Binding var text: String
    let prompt: String
    var tint = Color.kk.pink
    /// Large and unruled, for an address on its own.
    var isAddress = false
    /// As tall as what is in it, within these. Past them it scrolls.
    let heights: ClosedRange<CGFloat>
    let isTyping: FocusState<Bool>.Binding
    @ScaledMetric(relativeTo: .body) private var pitch: CGFloat = 24

    /// The text view's own: 5 beside its text, put outside so that the words start where the title does, and on iPad 8 over and under.
    private static let across: CGFloat = 5
    #if os(macOS)
    private static let down: CGFloat = 0
    /// How far up a rule goes to meet its line, as a part of the pitch: an exact line height puts each line above its foot.
    private static let lift: CGFloat = 1 / 4
    #else
    private static let down: CGFloat = 8
    private static let lift: CGFloat = 1 / 6
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space2) {
            TextField("Title", text: $title, prompt: Text("Title").foregroundStyle(Color.kk.inkMuted))
                .textFieldStyle(.plain)
                .font(.kk.title)
                .foregroundStyle(Color.kk.inkMuted)
                .help(title)
                .onSubmit { isTyping.wrappedValue = true }
            Color.kk.hairline.frame(height: 1)
                .overlay(alignment: .leading) { tint.frame(width: Metrics.space12, height: 3) }
            editor
        }
        .foregroundStyle(Color.kk.ink)
    }

    private var editor: some View {
        let font = isAddress ? Font.kk.readingTitle : Font.kk.reading
        let lineHeight = isAddress ? pitch * 1.5 : pitch
        return Text(verbatim: text + " ")
            .font(font)
            .lineHeight(.exact(points: lineHeight))
            .padding(.vertical, Self.down)
            .frame(maxWidth: .infinity, minHeight: heights.lowerBound, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .frame(maxHeight: heights.upperBound, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .overlay {
                TextEditor(text: $text)
                    .font(font)
                    .lineHeight(.exact(points: lineHeight))
                    .scrollContentBackground(.hidden)
                    .focused(isTyping)
                    .accessibilityLabel("Text")
                    .background {
                        if !isAddress { EditorRules(pitch: pitch).padding(.horizontal, Self.across).offset(y: -pitch * Self.lift) }
                    }
                    .padding(.horizontal, -Self.across)
            }
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(prompt)
                        .font(font)
                        .lineHeight(.exact(points: lineHeight))
                        .foregroundStyle(Color.kk.inkMuted)
                        .padding(.vertical, Self.down)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(.top, pitch / 4)
    }
}

/// Says what is wrong with what was written, or why it wasn't saved.
struct WarningLine: View {
    let message: String

    var body: some View {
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
}
