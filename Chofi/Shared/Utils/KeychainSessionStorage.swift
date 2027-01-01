//
//  KeychainSessionStorage.swift
//  Chofi
//
//  Created by Alfredo García on 31/12/26.
//

import Foundation
import Security

protocol SessionStorage {
    func load() -> Session?
    func save(_ session: Session)
    func clear()
}

/// Guarda la sesión en el Keychain como JSON (SPEC 14).
///
/// Si algo falla no lanza error: la sesión sigue en memoria y en el siguiente arranque se pide login.
struct KeychainSessionStorage: SessionStorage {

    private let service: String
    private let account = "current"

    init(service: String = "com.chofi.catalog.Chofi.session") {
        self.service = service
    }

    func load() -> Session? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    /// Borra antes de agregar: si la escritura falla, no queda guardado un `refreshToken` ya usado.
    func save(_ session: Session) {
        clear()
        guard let data = try? JSONEncoder().encode(session) else { return }

        var attributes = baseQuery
        attributes[kSecValueData as String] = data
        // Legible con el teléfono bloqueado después del primer desbloqueo, y sin pasar a otro dispositivo.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }
}
