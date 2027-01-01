//
//  MainTabView.swift
//  Chofi
//
//  Created by Juan Alfredo García González on 29/10/26.
//

import SwiftUI

struct MainTabView: View {
    @State var path = NavigationPath()
    
    var body: some View {
        TabView {
            NavigationStack(path: $path) {
                ProductListView()
            }
            .tabItem {
                Label("Productos", systemImage: "cart")
            }
        }
    }
}

#if DEBUG
struct MainTabView_Previews: PreviewProvider {
    static var previews: some View {
        MainTabView()
            .environment(SessionStore.preview())
    }
}
#endif
