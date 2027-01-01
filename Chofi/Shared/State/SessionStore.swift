//
//  SessionStore.swift
//  Chofi
//
//  Created by Alfredo García on 31/12/26.
//

import Foundation
import NetworkKit
import Observation

/// Única fuente de verdad de si hay sesión, y el único que la renueva (SPEC 14).
@MainActor
@Observable
final class SessionStore {

    private(set) var session: Session?

    /// Se renueva si al `accessToken` le queda menos de este tiempo.
    private static let refreshMargin: TimeInterval = 60

    private let storage: SessionStorage
    private let dataManager: AuthDataManagerProtocol
    private let now: () -> Date
    private var isRefreshing = false

    init(
        storage: SessionStorage = KeychainSessionStorage(),
        dataManager: AuthDataManagerProtocol = AuthDataManager(),
        now: @escaping () -> Date = Date.init
    ) {
        self.storage = storage
        self.dataManager = dataManager
        self.now = now
        session = storage.load()
    }

    /// Guarda la sesión y entra.
    func start(_ session: Session) {
        storage.save(session)
        self.session = session
    }

    /// Borra la sesión y sale. Solo en el dispositivo: no avisa al servicio.
    func close() {
        storage.clear()
        session = nil
    }

    /// Renueva la sesión si caducó o está por caducar.
    ///
    /// Nunca hay dos renovaciones a la vez: el servicio revoca la sesión si recibe un `refreshToken` ya usado.
    /// Solo un 401 cierra la sesión. Con cualquier otro error se conserva y se intenta la próxima vez.
    func refreshIfNeeded() async {
        guard !isRefreshing,
              let current = session,
              current.expiresAt.timeIntervalSince(now()) < Self.refreshMargin else { return }

        isRefreshing = true
        defer { isRefreshing = false }

        // La respuesta solo se aplica si la sesión sigue siendo la que inició la renovación.
        do {
            let renewed = try await dataManager.refresh(refreshToken: current.refreshToken)
            guard session == current else { return }
            start(renewed)
        } catch NetworkError.httpStatus(code: 401, _) {
            guard session == current else { return }
            close()
        } catch {
            // Sin conexión, 5xx, etc.: se sigue dentro.
        }
    }
}
