//
//  AuthRequests.swift
//  Chofi
//
//  Created by Alfredo García on 31/12/26.
//

import Foundation

/// Body de `POST /auth/login`.
struct LoginRequest: Encodable, Equatable, Sendable {
    let username: String
    let password: String
}

/// Body de `POST /auth/refresh`.
struct RefreshRequest: Encodable, Equatable, Sendable {
    let refreshToken: String

    enum CodingKeys: String, CodingKey {
        case refreshToken = "refresh_token"
    }
}
