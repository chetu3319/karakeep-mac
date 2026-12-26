import KarakeepKit
import SwiftUI

/// Every highlight in the library, newest first. Choosing one opens its page or PDF there.
struct HighlightList: View {
    let library: Library

    private var highlights: AllHighlights { library.allHighlights }

    private var chosen: Binding<Highlight.ID?> {
        Binding {
            library.selectedHighlight?.id
        } set: { id in
            guard id != library.selectedHighlight?.id else { return }
            let item = highlights.items.first { $0.id == id }
            Task { await library.open(item) }
        }
    }

    var body: some View {
        if !highlights.items.isEmpty || highlights.hasMore {
            rows
        } else if case .failed(let error) = highlights.phase {
            ListFailure(error: error) { Task { await library.load() } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if highlights.phase == .loaded {
            ListMessage(text: "No highlights yet. Select words on a page or in a PDF to highlight them.")
        } else {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var rows: some View {
        List(selection: chosen) {
            ForEach(highlights.items) { item in
                VStack(spacing: BookmarkListView.ruleGap) {
                    HighlightRow(item: item, isSelected: item.id == library.selectedHighlight?.id)
                    DottedRule(.sub)
                        .padding(.horizontal, Metrics.space2)
                        .opacity(item.id == highlights.items.last?.id ? 0 : 1)
                }
                .padding(.top, Metrics.space1)
                #if os(macOS)
                .background(SystemSelectionHidden())
                #endif
                .listRowInsets(BookmarkListView.rowInsets)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            if highlights.hasMore {
                ListEnd(more: highlights.more, what: "highlights") { Task { await highlights.loadMore() } }
            }
        }
        .modifier(LoadsNearEnd(isReady: highlights.phase == .loaded, count: highlights.items.count) { await highlights.loadMore() })
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        #if os(iOS)
        // In a task of its own: a redraw while it loads must not cancel it.
        .refreshable { await Task { await library.load() }.value }
        #endif
    }
}

/// The quote beside a bar of its colour, the note on it, and where it is from.
struct HighlightRow: View {
    let item: QuotedHighlight
    var isSelected = false

    var body: some View {
        let highlight = item.highlight
        HStack(alignment: .top, spacing: Metrics.space2) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Swatch.shade(highlight.color))
                .frame(width: 4)
                .accessibilityLabel("\(highlight.color.rawValue.capitalized) highlight")
            VStack(alignment: .leading, spacing: Metrics.space2) {
                Text(verbatim: highlight.text.map(Self.oneLine)?.nonBlank ?? "No quote was saved.")
                    .font(.kk.reading)
                    .foregroundStyle(Color.kk.ink)
                    .lineLimit(4)
                if let note = highlight.note?.nonBlank {
                    Text(verbatim: note)
                        .font(.kk.callout)
                        .foregroundStyle(Color.kk.ink)
                        .lineLimit(3)
                }
                HStack(alignment: .firstTextBaseline, spacing: Metrics.space2) {
                    Text(verbatim: item.source)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let date = highlight.createdAt {
                        Text(date, format: .dateTime.month(.abbreviated).day())
                            .fixedSize()
                    }
                }
                .font(.kk.caption)
                .foregroundStyle(Color.kk.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(Metrics.space2)
        .background { if isSelected { LiftedBox() } }
        .accessibilityElement(children: .combine)
    }

    /// A quote from a PDF breaks where its lines did.
    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

#Preview("Highlights, light") { HighlightRowPreview() }
#Preview("Highlights, dark") { HighlightRowPreview().preferredColorScheme(.dark) }

private struct HighlightRowPreview: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(PreviewBookmarks.quoted) { HighlightRow(item: $0, isSelected: $0.id == "h2") }
        }
        .padding(Metrics.space4)
        .frame(width: 320)
        .background(Color.kk.paper)
    }
}
