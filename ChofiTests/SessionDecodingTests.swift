//
//  SessionDecodingTests.swift
//  ChofiTests
//
//  Created by Alfredo García on 31/12/26.
//

import XCTest
@testable import Chofi

final class SessionDecodingTests: XCTestCase {

    func testDecodesServiceResponse() throws {
        let response = try decode(role: "ADMIN")

        XCTAssertEqual(response.accessToken, "access-1")
        XCTAssertEqual(response.refreshToken, "refresh-1")
        XCTAssertEqual(response.expiresIn, 900)
        XCTAssertEqual(response.user, SessionUser(id: 1, username: "alfredo", role: "ADMIN"))
    }

    func testUnknownRoleDoesNotFail() throws {
        XCTAssertEqual(try decode(role: "SUPERVISOR").user.role, "SUPERVISOR")
    }

    func testSessionExpiresAfterExpiresInSeconds() throws {
        let receivedAt = Date(timeIntervalSince1970: 1_000)

        let session = try decode(role: "ADMIN").session(receivedAt: receivedAt)

        XCTAssertEqual(session.expiresAt, Date(timeIntervalSince1970: 1_900))
        XCTAssertEqual(session.accessToken, "access-1")
        XCTAssertEqual(session.refreshToken, "refresh-1")
        XCTAssertEqual(session.user.username, "alfredo")
    }

    /// Misma forma que la respuesta de `/auth/login` y `/auth/refresh`.
    private func decode(role: String) throws -> SessionResponse {
        let json = """
        {
          "access_token": "access-1",
          "refresh_token": "refresh-1",
          "token_type": "Bearer",
          "expires_in": 900,
          "user": { "id": 1, "username": "alfredo", "role": "\(role)" }
        }
        """
        return try JSONDecoder().decode(SessionResponse.self, from: Data(json.utf8))
    }
}
