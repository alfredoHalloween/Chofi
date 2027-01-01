//
//  RootView.swift
//  Chofi
//
//  Created by Alfredo García on 31/12/26.
//

import SwiftUI

/// Raíz de la app: login sin sesión, pestañas con sesión (SPEC 14).
///
/// Alterna entre dos vistas para que al salir se descarte `MainTabView` con todo su estado.
struct RootView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if sessionStore.session != nil {
                MainTabView()
            } else {
                LoginView()
            }
        }
        // `initial` cubre el arranque. El catálogo se muestra sin esperar a la renovación.
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            // No usar `.task`: si se cancela a media renovación, se pierde el `refreshToken` nuevo.
            Task { await sessionStore.refreshIfNeeded() }
        }
    }
}

#if DEBUG
#Preview("Sin sesión") {
    RootView()
        .environment(SessionStore.preview(session: nil))
}

#Preview("Con sesión") {
    RootView()
        .environment(SessionStore.preview())
}
#endif
