import KarakeepKit
import SwiftUI

/// The signed-in window: sidebar, bookmark list, detail.
struct LibraryView: View {
    let library: Library
    @State private var isAddingLink = false

    var body: some View {
        NavigationSplitView {
            SidebarView(library: library)
                #if os(macOS)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
                #else
                // Text is larger here and the rows deeper set, and "All bookmarks" must fit.
                .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 320)
                #endif
        } content: {
            BookmarkListView(library: library)
                .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 420)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem {
                        Button("Add Link…", systemImage: "plus") { isAddingLink = true }
                            .help("Add a link (⌘N)")
                    }
                }
        } detail: {
            DetailView(library: library)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
        }
        .navigationTitle("Karakeep")
        .sheet(isPresented: $isAddingLink) { AddLinkSheet(library: library) }
        .focusedSceneValue(\.isAddingLink, $isAddingLink)
    }
}

#Preview("Library, light") {
    Loaded { LibraryView(library: $0) }.frame(width: 960, height: 600)
}
#Preview("Library, dark") {
    Loaded { LibraryView(library: $0) }.frame(width: 960, height: 600)
        .preferredColorScheme(.dark)
}
