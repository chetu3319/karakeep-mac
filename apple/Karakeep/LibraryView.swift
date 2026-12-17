import KarakeepKit
import SwiftUI

/// The signed-in window: sidebar, bookmark list, detail.
struct LibraryView: View {
    let library: Library

    var body: some View {
        NavigationSplitView {
            SidebarView(library: library)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
        } content: {
            BookmarkListView(library: library)
                .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 420)
        } detail: {
            DetailPlaceholderView(library: library)
        }
        .navigationTitle("Karakeep")
    }
}

#Preview("Library, light") {
    Loaded { LibraryView(library: $0) }.frame(width: 960, height: 600)
}
#Preview("Library, dark") {
    Loaded { LibraryView(library: $0) }.frame(width: 960, height: 600)
        .preferredColorScheme(.dark)
}
