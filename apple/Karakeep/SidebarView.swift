import KarakeepKit
import SwiftUI

struct SidebarView: View {
    @Bindable var library: Library

    var body: some View {
        List(selection: $library.selection) {
            Label(SidebarItem.all.title, systemImage: SidebarItem.all.systemImage)
                .tag(SidebarItem.all)
        }
        .listStyle(.sidebar)
    }
}
