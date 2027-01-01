//
//  SessionResponse.swift
//  Chofi
//
//  Created by Alfredo García on 31/12/26.
//

import Foundation

/// Respuesta de `/auth/login` y `/auth/refresh`.
struct SessionResponse: Decodable, Sendable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int       // segundos
    let user: SessionUser

    enum CodingKeys: String, CodingKey {
        case user
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }

    /// Convierte la duración relativa del servicio en una fecha de caducidad.
    func session(receivedAt date: Date) -> Session {
        Session(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: date.addingTimeInterval(TimeInterval(expiresIn)),
            user: user
        )
    }
}
