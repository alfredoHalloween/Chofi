//
//  Session.swift
//  Chofi
//
//  Created by Alfredo García on 31/12/26.
//

import Foundation

struct SessionUser: Codable, Equatable, Sendable {
    let id: Int
    let username: String
    /// "ADMIN" o "CAJERO". Es `String` para que un rol nuevo en el servicio no impida entrar.
    let role: String
}

/// Sesión que se guarda en el Keychain como JSON.
struct Session: Codable, Equatable, Sendable {
    let accessToken: String
    let refreshToken: String
    /// Momento de la respuesta + `expires_in`.
    let expiresAt: Date
    let user: SessionUser
}
