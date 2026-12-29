import KarakeepKit
import SwiftUI

/// One citation of the PDF: what is printed of it, the paper it is, and what it is cited for.
struct CitationCard: View {
    let reader: PDFReader
    let width: CGFloat
    @Environment(\.openURL) private var openURL

    private var lookup: CitationLookup { reader.lookup }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space3) {
            // Kept with the paper, to be compared with it.
            Text(verbatim: lookup.citation?.reference ?? "")
                .font(.kk.callout)
                .foregroundStyle(lookup.paper == nil ? Color.kk.ink : Color.kk.inkMuted)
                .lineLimit(lookup.paper == nil ? 8 : 4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            DottedRule(.sub)
            switch lookup.phase {
            case .looking: waiting("Looking this paper up…")
            case .found(let paper, let isWhole): found(paper, isWhole: isWhole)
            case .notFound: message("Couldn't find this paper online.")
            case .unavailable: message("Can't look this paper up right now.")
            }
            if let reason = lookup.reason {
                DottedRule(.sub)
                VStack(alignment: .leading, spacing: Metrics.space1) {
                    AIKicker()
                    Text(verbatim: reason)
                        .font(.kk.body)
                        .foregroundStyle(Color.kk.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            if lookup.saving == .failed { message("Couldn't save this paper.") }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Metrics.space2) {
                    paperKeys
                    references
                }
                VStack(alignment: .leading, spacing: Metrics.space2) {
                    HStack(spacing: Metrics.space2) { paperKeys }
                    references
                }
            }
        }
        .modifier(WordsCardFrame(label: "Citation", width: width, edge: .kk.inkMuted, dots: .note) { lookup.close() })
        .onChange(of: lookup.phase) { announce($1) }
        .onChange(of: lookup.saving) {
            if $1 == .failed { AccessibilityNotification.Announcement("Couldn't save this paper.").post() }
        }
    }

    @ViewBuilder private func found(_ paper: CitedPaper, isWhole: Bool) -> some View {
        VStack(alignment: .leading, spacing: Metrics.space1) {
            Text(verbatim: paper.title)
                .font(.kk.headline)
                .foregroundStyle(Color.kk.ink)
                .accessibilityAddTraits(.isHeader)
            if let line = Self.byline(paper) {
                Text(verbatim: line)
                    .font(.kk.callout)
                    .foregroundStyle(Color.kk.inkMuted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        switch paper.summary {
        case .semanticScholar(let text): summary(text) {
            if let page = paper.semanticScholar {
                Link("Summary from Semantic Scholar", destination: page).underline().buttonStyle(.plain)
            } else {
                Text("Summary from Semantic Scholar")
            }
        }
        case .abstract(let text): summary(text) { Text("From the abstract") }
        case nil where !isWhole: waiting("Looking for a summary…")
        case nil: message("No summary found.")
        }
    }

    private func summary(_ text: String, @ViewBuilder from source: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Metrics.space1) {
            Text(verbatim: text)
                .font(.kk.body)
                .foregroundStyle(Color.kk.ink)
                .fixedSize(horizontal: false, vertical: true)
            source()
                .font(.kk.callout)
                .foregroundStyle(Color.kk.inkMuted)
        }
    }

    private func waiting(_ text: LocalizedStringKey) -> some View {
        HStack(spacing: Metrics.space2) {
            ProgressView().controlSize(.small)
            message(text)
        }
    }

    private func message(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.kk.callout)
            .foregroundStyle(Color.kk.inkMuted)
    }

    @ViewBuilder private var paperKeys: some View {
        if lookup.phase == .unavailable { Button("Try again") { lookup.retry() } }
        if let paper = lookup.paper {
            switch lookup.saving {
            case .saved: Button("Open in library") { Task { await lookup.openSaved() } }
            case .failed: Button("Try again") { lookup.save() }
            case .saving: Button("Saving…") {}.disabled(true)
            case .notSaved: Button("Save to library") { lookup.save() }
            case .checking, nil: Button("Save to library") {}.disabled(true)
            }
            Button("Open paper") { openURL(paper.address) }
        }
    }

    private var references: some View { Button("Show in references") { reader.showInReferences() } }

    /// "First Author and 5 others, 2017".
    static func byline(_ paper: CitedPaper) -> String? {
        let names = switch paper.authors.count {
        case 0: ""
        case 1...3: paper.authors.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        default: "\(paper.authors[0]) and \(paper.authors.count - 1) others"
        }
        return [names, paper.year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ").nonBlank
    }

    private func announce(_ phase: CitationLookup.Phase) {
        let text: String? = switch phase {
        case .looking: nil
        case .found(let paper, _): paper.title
        case .notFound: "Couldn't find this paper online."
        case .unavailable: "Can't look this paper up right now."
        }
        if let text { AccessibilityNotification.Announcement(text).post() }
    }
}

/// The way back from the references, at the foot of the pages.
struct WayBackKey: View {
    let reader: PDFReader

    var body: some View {
        if let page = reader.wayBack?.first?.page {
            Button("Back to page \(page + 1)") { reader.goBack() }
                .buttonStyle(KeyButtonStyle())
                .padding(Metrics.space4)
        }
    }
}
