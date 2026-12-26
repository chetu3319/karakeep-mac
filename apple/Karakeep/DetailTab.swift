import KarakeepKit
import SwiftUI

/// The two faces of a bookmark with something to read: a web link, a PDF or a paper. `web` is "read it", whichever it is, and keeps
/// its old name so the remembered choice survives.
enum DetailTab: String, CaseIterable, Identifiable {
    case details, web

    /// Where the last choice is kept.
    static let storageKey = "detail.tab"

    var id: Self { self }

    func title(for reading: Reading?) -> String {
        switch self {
        case .details: "Details"
        case .web:
            if case .pdf = reading { "PDF" } else { "Web" }
        }
    }
}

struct DetailTabPicker: View {
    @Binding var tab: DetailTab
    let reading: Reading?
    #if os(iOS)
    @ScaledMetric private var width = 176.0
    #endif

    var body: some View {
        Picker("View", selection: $tab) {
            ForEach(DetailTab.allCases) { Text($0.title(for: reading)).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        #if os(macOS)
        .fixedSize()
        #else
        // At its own width the words touch the ends of the chosen part. Its height is the toolbar's.
        .frame(width: width)
        #endif
    }
}
