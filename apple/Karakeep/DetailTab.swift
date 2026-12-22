import SwiftUI

/// The two faces of a web link in the detail pane.
enum DetailTab: String, CaseIterable, Identifiable {
    case details, web

    /// Where the last choice is kept.
    static let storageKey = "detail.tab"

    var id: Self { self }
    var title: String {
        switch self {
        case .details: "Details"
        case .web: "Web"
        }
    }
}

struct DetailTabPicker: View {
    @Binding var tab: DetailTab

    var body: some View {
        Picker("View", selection: $tab) {
            ForEach(DetailTab.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}
