//
//  AuthDataManager.swift
//  Chofi
//
//  Created by Alfredo García on 31/12/26.
//

import Foundation
import NetworkKit

protocol AuthDataManagerProtocol {
    func login(username: String, password: String) async throws -> Session
    func refresh(refreshToken: String) async throws -> Session
}

final class AuthDataManager: AuthDataManagerProtocol {

    private let client: any NetworkClient

    init(client: any NetworkClient = NetworkManager()) {
        self.client = client
    }

    func login(username: String, password: String) async throws -> Session {
        return try await requestSession(.login(LoginRequest(username: username, password: password)))
    }

    /// Cada renovación invalida el `refreshToken` enviado: nunca deben hacerse dos a la vez (SPEC 14).
    func refresh(refreshToken: String) async throws -> Session {
        return try await requestSession(.refresh(RefreshRequest(refreshToken: refreshToken)))
    }

    private func requestSession(_ endpoint: AuthEndpoint) async throws -> Session {
        let response: SessionResponse = try await client.request(endpoint)
        return response.session(receivedAt: Date())
    }
}
