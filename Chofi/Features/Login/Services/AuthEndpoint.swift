//
//  AuthEndpoint.swift
//  Chofi
//
//  Created by Alfredo García on 31/12/26.
//

import Foundation
import NetworkKit

enum AuthEndpoint: Endpoint {
    case login(LoginRequest)      // POST /auth/login
    case refresh(RefreshRequest)  // POST /auth/refresh

    var baseURL: String {
        APIConfig.baseURL
    }

    var path: String {
        switch self {
        case .login: return "/auth/login"
        case .refresh: return "/auth/refresh"
        }
    }

    var method: HTTPMethod {
        switch self {
        case .login, .refresh: return .post
        }
    }

    var body: (any Encodable)? {
        switch self {
        case .login(let request): return request
        case .refresh(let request): return request
        }
    }
}
