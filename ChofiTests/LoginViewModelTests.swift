//
//  LoginViewModelTests.swift
//  ChofiTests
//
//  Created by Alfredo García on 31/12/26.
//

import NetworkKit
import XCTest
@testable import Chofi

@MainActor
final class LoginViewModelTests: XCTestCase {

    private let session = Session(
        accessToken: "access-1",
        refreshToken: "refresh-1",
        expiresAt: Date(timeIntervalSince1970: 1_000_000),
        user: SessionUser(id: 1, username: "alfredo", role: "ADMIN")
    )
    private let connectionMessage = "No se pudo iniciar sesión. Revisa tu conexión e intenta de nuevo."

    // MARK: - canSubmit

    func testCanSubmitRequiresBothFields() {
        let cases: [(username: String, password: String, expected: Bool)] = [
            ("", "", false),
            ("alfredo", "", false),
            ("", "secreta", false),
            ("   ", "secreta", false),
            ("alfredo", "   ", false),
            ("alfredo", "secreta", true)
        ]

        for (username, password, expected) in cases {
            let viewModel = makeViewModel(FakeAuthDataManager(.success(session)), username, password)
            XCTAssertEqual(viewModel.canSubmit, expected, "\"\(username)\" / \"\(password)\"")
        }
    }

    func testLoginWithoutFieldsDoesNotCallService() async {
        let dataManager = FakeAuthDataManager(.success(session))

        let result = await makeViewModel(dataManager, "alfredo", "").login()

        XCTAssertNil(result)
        XCTAssertEqual(dataManager.received.count, 0)
    }

    // MARK: - Envío

    func testLoginTrimsUsernameAndKeepsPassword() async {
        let dataManager = FakeAuthDataManager(.success(session))
        let viewModel = makeViewModel(dataManager, "  alfredo \n", " secreta ")

        let result = await viewModel.login()

        XCTAssertEqual(result, session)
        XCTAssertEqual(viewModel.state.data, session)
        XCTAssertEqual(dataManager.received.map(\.username), ["alfredo"])
        XCTAssertEqual(dataManager.received.map(\.password), [" secreta "])
    }

    func testSecondSubmitWhileLoadingDoesNotCallService() async {
        let dataManager = FakeAuthDataManager(.success(session))
        let viewModel = makeViewModel(dataManager)
        let held = expectation(description: "Petición en curso")
        dataManager.onHold = { held.fulfill() }
        let first = Task { await viewModel.login() }
        await fulfillment(of: [held], timeout: 2)

        XCTAssertTrue(viewModel.state.isLoading)
        XCTAssertFalse(viewModel.canSubmit)
        let second = await viewModel.login()
        dataManager.release()
        let firstResult = await first.value

        XCTAssertNil(second)
        XCTAssertEqual(firstResult, session)
        XCTAssertEqual(dataManager.received.count, 1)
    }

    // MARK: - Errores

    func test401And429ShowServiceMessage() async {
        for code in [401, 429] {
            let message = await errorMessage(for: status(code, #"{"message": "Mensaje \#(code)"}"#))
            XCTAssertEqual(message, "Mensaje \(code)")
        }
    }

    func testUnreadable401And429ShowDefaultMessage() async {
        for body in ["", "<html></html>", #"{"message": ""}"#] {
            let unauthorized = await errorMessage(for: status(401, body))
            XCTAssertEqual(unauthorized, "Usuario o contraseña incorrectos")

            let locked = await errorMessage(for: status(429, body))
            XCTAssertEqual(locked, "Cuenta bloqueada temporalmente, intenta más tarde")
        }
    }

    func testOtherErrorsShowConnectionMessage() async {
        let errors = [
            NetworkError.transport(URLError(.notConnectedToInternet)),
            status(503, #"{"message": "Servicio no disponible"}"#)
        ]
        for error in errors {
            let message = await errorMessage(for: error)
            XCTAssertEqual(message, connectionMessage)
        }
    }

    func testErrorKeepsFieldsAndClearsOnRetry() async {
        let dataManager = FakeAuthDataManager(.failure(status(401, "")))
        let viewModel = makeViewModel(dataManager)

        let failed = await viewModel.login()

        XCTAssertNil(failed)
        XCTAssertNotNil(viewModel.state.error)
        XCTAssertEqual(viewModel.username, "alfredo")
        XCTAssertEqual(viewModel.password, "secreta")
        XCTAssertTrue(viewModel.canSubmit)

        dataManager.result = .success(session)
        let retried = await viewModel.login()

        XCTAssertEqual(retried, session)
        XCTAssertNil(viewModel.state.error)
    }

    // MARK: - Auxiliares

    private func makeViewModel(
        _ dataManager: FakeAuthDataManager,
        _ username: String = "alfredo",
        _ password: String = "secreta"
    ) -> LoginViewModel {
        let viewModel = LoginViewModel(dataManager: dataManager)
        viewModel.username = username
        viewModel.password = password
        return viewModel
    }

    private func errorMessage(for error: NetworkError) async -> String? {
        let viewModel = makeViewModel(FakeAuthDataManager(.failure(error)))
        _ = await viewModel.login()
        return viewModel.state.error
    }

    private func status(_ code: Int, _ body: String) -> NetworkError {
        .httpStatus(code: code, data: Data(body.utf8))
    }
}

@MainActor
private final class FakeAuthDataManager: AuthDataManagerProtocol {
    var result: Result<Session, Error>
    private(set) var received: [(username: String, password: String)] = []
    /// Si no es `nil`, la petición avisa y se detiene hasta `release()`.
    var onHold: (() -> Void)?
    private var continuation: CheckedContinuation<Void, Never>?

    init(_ result: Result<Session, Error>) {
        self.result = result
    }

    func login(username: String, password: String) async throws -> Session {
        received.append((username, password))
        if let onHold {
            await withCheckedContinuation {
                continuation = $0
                onHold()
            }
        }
        return try result.get()
    }

    func refresh(refreshToken: String) async throws -> Session {
        try result.get()
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }
}
