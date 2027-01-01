//
//  AuthEndpointTests.swift
//  ChofiTests
//
//  Created by Alfredo García on 31/12/26.
//

import XCTest
@testable import Chofi

/// Fija las rutas y los bodies de `AuthEndpoint` contra el contrato de msvc-auth (SPEC 14).
final class AuthEndpointTests: XCTestCase {

    func testLoginIsPostAuthLoginWithCredentials() throws {
        let endpoint = AuthEndpoint.login(LoginRequest(username: "alfredo", password: " secreta "))

        XCTAssertEqual(endpoint.path, "/auth/login")
        XCTAssertEqual(endpoint.method, .post)
        XCTAssertEqual(try jsonBody(of: endpoint), ["username": "alfredo", "password": " secreta "])
    }

    func testRefreshIsPostAuthRefreshWithRefreshToken() throws {
        let endpoint = AuthEndpoint.refresh(RefreshRequest(refreshToken: "refresh-1"))

        XCTAssertEqual(endpoint.path, "/auth/refresh")
        XCTAssertEqual(endpoint.method, .post)
        XCTAssertEqual(try jsonBody(of: endpoint), ["refresh_token": "refresh-1"])
    }

    private func jsonBody(of endpoint: AuthEndpoint) throws -> [String: String] {
        let data = try XCTUnwrap(endpoint.makeURLRequest().httpBody)
        return try JSONDecoder().decode([String: String].self, from: data)
    }
}
