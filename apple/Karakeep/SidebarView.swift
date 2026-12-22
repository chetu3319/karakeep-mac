import KarakeepKit
import SwiftUI

struct SidebarView: View {
    @Bindable var library: Library

    var body: some View {
        List(selection: $library.selection) {
            Label("All bookmarks", systemImage: "tray.full")
                .tag(SidebarItem.all)
        }
        .listStyle(.sidebar)
    }
}
