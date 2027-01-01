//
//  LoginViewModel.swift
//  Chofi
//
//  Created by Alfredo García on 31/12/26.
//

import Foundation
import NetworkKit
import Observation

@MainActor
@Observable
final class LoginViewModel {

    var username = ""
    var password = ""

    private(set) var state: LoaderState<Session> = .idle

    private let dataManager: AuthDataManagerProtocol

    init(dataManager: AuthDataManagerProtocol = AuthDataManager()) {
        self.dataManager = dataManager
    }

    var canSubmit: Bool {
        !state.isLoading && !trimmed(username).isEmpty && !trimmed(password).isEmpty
    }

    /// Envía las credenciales. Regresa la sesión, o nil si falló o ya había una petición en curso.
    func login() async -> Session? {
        guard canSubmit else { return nil }

        state = .loading

        do {
            // La contraseña se envía tal como se escribió: sus espacios pueden ser parte de ella.
            let session = try await dataManager.login(username: trimmed(username), password: password)
            state = .loaded(session)
            return session
        } catch {
            state = .error(Self.message(for: error))
            return nil
        }
    }

    // MARK: - Privado

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Error del servicio: `{"message"}` en español.
    private struct ServiceError: Decodable {
        let message: String
    }

    /// En 401 y 429 se muestra el mensaje del servicio, porque `localizedDescription` no los distingue.
    private static func message(for error: Error) -> String {
        switch error {
        case NetworkError.httpStatus(code: 401, let data):
            return serviceMessage(in: data) ?? "Usuario o contraseña incorrectos"
        case NetworkError.httpStatus(code: 429, let data):
            return serviceMessage(in: data) ?? "Cuenta bloqueada temporalmente, intenta más tarde"
        default:
            return "No se pudo iniciar sesión. Revisa tu conexión e intenta de nuevo."
        }
    }

    private static func serviceMessage(in data: Data) -> String? {
        guard let message = try? JSONDecoder().decode(ServiceError.self, from: data).message,
              !message.isEmpty else { return nil }
        return message
    }
}
