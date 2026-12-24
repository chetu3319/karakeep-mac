import KarakeepKit
import SwiftUI

/// The two faces of a bookmark with something to read: a web link or a PDF. `web` is "read it", whichever it is, and keeps
/// its old name so the remembered choice survives.
enum DetailTab: String, CaseIterable, Identifiable {
    case details, web

    /// Where the last choice is kept.
    static let storageKey = "detail.tab"

    var id: Self { self }

    func title(for kind: Bookmark.Kind) -> String {
        switch self {
        case .details: "Details"
        case .web: kind == .pdf ? "PDF" : "Web"
        }
    }
}

struct DetailTabPicker: View {
    @Binding var tab: DetailTab
    let kind: Bookmark.Kind

    var body: some View {
        Picker("View", selection: $tab) {
            ForEach(DetailTab.allCases) { Text($0.title(for: kind)).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}
