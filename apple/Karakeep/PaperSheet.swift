import KarakeepKit
import SwiftUI

/// An arXiv paper, the same however it was saved: authors and date, abstract, and arXiv's facts about it.
struct PaperSheet: View {
    let paper: ArxivPaper
    let bookmark: Bookmark
    /// Karakeep would not take the details or the file.
    var isUnsaved = false

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space3) {
            if let date = paper.published {
                Text(date.objectDate)
                    .font(.kk.kicker)
                    .textCase(.uppercase)
                    .tracking(0.88)
                    .foregroundStyle(Color.kk.inkMuted)
            }
            if let byline = paper.byline {
                Text(byline)
                    .font(.kk.reading.italic())
                    .foregroundStyle(Color.kk.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let abstract = paper.abstract.nonBlank {
                DottedRule(.sub)
                Text(abstract)
                    .font(.kk.reading)
                    .foregroundStyle(Color.kk.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Metrics.space2) {
                ForEach(facts, id: \.label) { fact in
                    DottedRule(.sub)
                    FactRow(label: fact.label, value: fact.value, help: fact.value)
                }
            }
            if isUnsaved {
                Text("Couldn't save this to Karakeep. It will be tried again next time.")
                    .font(.kk.body)
                    .foregroundStyle(Color.kk.inkMuted)
            }
        }
        .textSelection(.enabled)
        .padding(.horizontal, Metrics.space4)
        .padding(.vertical, Metrics.space6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { ObjectSurface(RoundedRectangle(cornerRadius: Metrics.radiusMd)) }
    }

    private var facts: [(label: String, value: String)] {
        let subjects = ([paper.primarySubject].compactMap(\.self) + paper.subjects.filter { $0 != paper.primarySubject })
        let revised = paper.updated.flatMap { $0 == paper.published ? nil : $0.objectDate }
        let all: [(String, String?)] = [
            ("arXiv", paper.id.name), ("Subjects", subjects.joined(separator: ", ")), ("Journal", paper.journal),
            ("DOI", paper.doi), ("Comment", paper.comment), ("Revised", revised), ("Saved", bookmark.createdAt.objectDate),
        ]
        return all.compactMap { label, value in value?.nonBlank.map { (label, $0) } }
    }
}

#Preview("Paper") {
    PaperSheet(paper: PreviewPaper.paper, bookmark: PreviewBookmarks.link)
        .padding(Metrics.space8)
        .frame(width: 640)
        .background(Color.kk.paperRaised)
}

/// An invented paper.
enum PreviewPaper {
    static let paper: ArxivPaper = {
        var paper = ArxivPaper(id: ArxivID("2401.01234v2")!)
        paper.title = "On the Folding of Maps"
        paper.abstract = "We compare ten map folds by how fast they open and how well they survive rain. "
            + "The third is best on both counts, and we explain why."
        paper.authors = ["Rowan Teague", "Ines Marlowe"]
        paper.published = Date(timeIntervalSince1970: 1_704_200_000)
        paper.updated = Date(timeIntervalSince1970: 1_706_200_000)
        paper.primarySubject = "cs.CG"
        paper.subjects = ["cs.CG", "math.MG"]
        paper.comment = "12 pages, 4 figures"
        return paper
    }()
}
