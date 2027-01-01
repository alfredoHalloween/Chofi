//
//  SessionStoreTests.swift
//  ChofiTests
//
//  Created by Alfredo García on 31/12/26.
//

import NetworkKit
import XCTest
@testable import Chofi

@MainActor
final class SessionStoreTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_000_000)

    // MARK: - Guardar y borrar

    func testInitRestoresSavedSession() {
        let saved = makeSession("1", expiresIn: 900)

        XCTAssertEqual(makeStore(FakeSessionStorage(saved)).session, saved)
        XCTAssertNil(makeStore(FakeSessionStorage()).session)
    }

    func testStartSavesSession() {
        let storage = FakeSessionStorage()
        let store = makeStore(storage)
        let session = makeSession("1", expiresIn: 900)

        store.start(session)

        XCTAssertEqual(store.session, session)
        XCTAssertEqual(storage.stored, session)
    }

    func testCloseClearsSession() {
        let storage = FakeSessionStorage(makeSession("1", expiresIn: 900))
        let store = makeStore(storage)

        store.close()

        XCTAssertNil(store.session)
        XCTAssertNil(storage.stored)
    }

    // MARK: - Cuándo se renueva

    func testWithoutSessionDoesNotRefresh() async {
        let dataManager = FakeAuthDataManager()

        await makeStore(FakeSessionStorage(), dataManager).refreshIfNeeded()

        XCTAssertEqual(dataManager.receivedTokens, [])
    }

    func testValidTokenDoesNotRefresh() async {
        for remaining in [900.0, 60] {
            let dataManager = FakeAuthDataManager()
            let storage = FakeSessionStorage(makeSession("1", expiresIn: remaining))

            await makeStore(storage, dataManager).refreshIfNeeded()

            XCTAssertEqual(dataManager.receivedTokens, [], "Con \(remaining) s restantes")
        }
    }

    func testExpiredOrExpiringTokenRefreshesAndSaves() async {
        for remaining in [59.0, 0, -3_600] {
            let renewed = makeSession("2", expiresIn: 900)
            let dataManager = FakeAuthDataManager(.success(renewed))
            let storage = FakeSessionStorage(makeSession("1", expiresIn: remaining))
            let store = makeStore(storage, dataManager)

            await store.refreshIfNeeded()

            XCTAssertEqual(dataManager.receivedTokens, ["refresh-1"], "Con \(remaining) s restantes")
            XCTAssertEqual(store.session, renewed)
            XCTAssertEqual(storage.stored, renewed)
        }
    }

    func testSimultaneousCallsSendOneRequest() async {
        let dataManager = FakeAuthDataManager(.success(makeSession("2", expiresIn: 900)))
        let store = makeStore(FakeSessionStorage(makeSession("1", expiresIn: 0)), dataManager)
        let first = await startHeldRefresh(store, dataManager)

        await store.refreshIfNeeded()
        dataManager.release()
        await first.value

        XCTAssertEqual(dataManager.receivedTokens, ["refresh-1"])
        XCTAssertEqual(store.session?.refreshToken, "refresh-2")
    }

    // MARK: - Errores

    func test401ClosesSession() async {
        let storage = FakeSessionStorage(makeSession("1", expiresIn: 0))
        let store = makeStore(storage, FakeAuthDataManager(.failure(status(401))))

        await store.refreshIfNeeded()

        XCTAssertNil(store.session)
        XCTAssertNil(storage.stored)
    }

    func testOtherErrorsKeepSessionAndAllowRetry() async {
        for error in [NetworkError.transport(URLError(.notConnectedToInternet)), status(503)] {
            let session = makeSession("1", expiresIn: 0)
            let storage = FakeSessionStorage(session)
            let dataManager = FakeAuthDataManager(.failure(error))
            let store = makeStore(storage, dataManager)

            await store.refreshIfNeeded()

            XCTAssertEqual(store.session, session)
            XCTAssertEqual(storage.stored, session)

            await store.refreshIfNeeded()
            XCTAssertEqual(dataManager.receivedTokens.count, 2)
        }
    }

    // MARK: - Cambios durante la renovación

    func testClosingDuringRefreshDoesNotReviveSession() async {
        let storage = FakeSessionStorage(makeSession("1", expiresIn: 0))
        let dataManager = FakeAuthDataManager(.success(makeSession("2", expiresIn: 900)))
        let store = makeStore(storage, dataManager)
        let refresh = await startHeldRefresh(store, dataManager)

        store.close()
        dataManager.release()
        await refresh.value

        XCTAssertNil(store.session)
        XCTAssertNil(storage.stored)
    }

    func testLate401DoesNotCloseNewSession() async {
        let storage = FakeSessionStorage(makeSession("1", expiresIn: 0))
        let dataManager = FakeAuthDataManager(.failure(status(401)))
        let store = makeStore(storage, dataManager)
        let refresh = await startHeldRefresh(store, dataManager)
        let newSession = makeSession("nueva", expiresIn: 900)

        store.close()
        store.start(newSession)
        dataManager.release()
        await refresh.value

        XCTAssertEqual(store.session, newSession)
        XCTAssertEqual(storage.stored, newSession)
    }

    // MARK: - Auxiliares

    private func makeStore(
        _ storage: FakeSessionStorage,
        _ dataManager: FakeAuthDataManager? = nil
    ) -> SessionStore {
        SessionStore(storage: storage, dataManager: dataManager ?? FakeAuthDataManager(), now: { [now] in now })
    }

    private func makeSession(_ suffix: String, expiresIn: TimeInterval) -> Session {
        Session(
            accessToken: "access-\(suffix)",
            refreshToken: "refresh-\(suffix)",
            expiresAt: now.addingTimeInterval(expiresIn),
            user: SessionUser(id: 1, username: "alfredo", role: "ADMIN")
        )
    }

    private func status(_ code: Int) -> NetworkError {
        .httpStatus(code: code, data: Data())
    }

    /// Inicia una renovación y regresa cuando la petición ya está en curso, detenida hasta `release()`.
    private func startHeldRefresh(
        _ store: SessionStore,
        _ dataManager: FakeAuthDataManager
    ) async -> Task<Void, Never> {
        let held = expectation(description: "Petición en curso")
        dataManager.onHold = { held.fulfill() }
        let task = Task { await store.refreshIfNeeded() }
        await fulfillment(of: [held], timeout: 2)
        return task
    }
}

/// Usa un servicio propio para no tocar la sesión real de la app.
final class KeychainSessionStorageTests: XCTestCase {

    private let storage = KeychainSessionStorage(service: "com.chofi.catalog.ChofiTests.session")

    override func setUp() {
        storage.clear()
    }

    override func tearDown() {
        storage.clear()
    }

    func testSavesReplacesAndClears() {
        XCTAssertNil(storage.load())

        storage.save(makeSession("1"))
        XCTAssertEqual(storage.load(), makeSession("1"))

        storage.save(makeSession("2"))
        XCTAssertEqual(storage.load(), makeSession("2"))

        storage.clear()
        XCTAssertNil(storage.load())
    }

    private func makeSession(_ suffix: String) -> Session {
        Session(
            accessToken: "access-\(suffix)",
            refreshToken: "refresh-\(suffix)",
            expiresAt: Date(timeIntervalSince1970: 1_000_000),
            user: SessionUser(id: 1, username: "alfredo", role: "ADMIN")
        )
    }
}

// MARK: - Dobles

private final class FakeSessionStorage: SessionStorage {
    private(set) var stored: Session?

    init(_ stored: Session? = nil) {
        self.stored = stored
    }

    func load() -> Session? { stored }
    func save(_ session: Session) { stored = session }
    func clear() { stored = nil }
}

@MainActor
private final class FakeAuthDataManager: AuthDataManagerProtocol {
    private let result: Result<Session, Error>
    private(set) var receivedTokens: [String] = []
    /// Si no es `nil`, la petición avisa y se detiene hasta `release()`.
    var onHold: (() -> Void)?
    private var continuation: CheckedContinuation<Void, Never>?

    init(_ result: Result<Session, Error> = .failure(URLError(.badServerResponse))) {
        self.result = result
    }

    func login(username: String, password: String) async throws -> Session {
        try result.get()
    }

    func refresh(refreshToken: String) async throws -> Session {
        receivedTokens.append(refreshToken)
        if let onHold {
            await withCheckedContinuation {
                continuation = $0
                onHold()
            }
        }
        return try result.get()
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }
}
