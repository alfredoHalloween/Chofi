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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hasSession: Bool {
        sessionStore.session != nil
    }

    var body: some View {
        ZStack {
            if hasSession {
                MainTabView()
                    .transition(.opacity)
            } else {
                LoginView()
                    .transition(loginTransition)
            }
        }
        // Solo al entrar o salir: renovar la sesión no cambia `hasSession`.
        .animation(.easeInOut(duration: 0.4), value: hasSession)
        // Toda la app es oscura, también el login y el listado mientras carga o si falla.
        .preferredColorScheme(.dark)
        // `initial` cubre el arranque. El catálogo se muestra sin esperar a la renovación.
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            // No usar `.task`: si se cancela a media renovación, se pierde el `refreshToken` nuevo.
            Task { await sessionStore.refreshIfNeeded() }
        }
    }

    /// El login se acerca al desvanecerse y regresa igual al salir. Con "Reducir movimiento" solo se desvanece.
    private var loginTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.15))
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
