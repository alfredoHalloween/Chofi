//
//  ChofiApp.swift
//  Chofi
//
//  Created by Juan Alfredo García González on 29/10/26.
//

import SwiftUI

@main
struct ChofiApp: App {
    @State private var sessionStore = SessionStore()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environment(sessionStore)
        }
    }
}
