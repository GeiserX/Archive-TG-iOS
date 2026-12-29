import Foundation
import Security

/// Where the logins are kept, each in a record of its own. The Keychain in the app; an in-memory stand-in in tests.
protocol SessionVault: Sendable {
    /// The records that are there, readable or not.
    func names() throws -> [String]
    func load(_ name: String) throws -> StoredSession?
    func save(_ session: StoredSession, as name: String) throws
    func delete(_ name: String) throws
}

/// The record of the versions that kept one login. After the update it stays where it is and becomes the first entry, so
/// no moment of the update can lose it. No new login ever gets this name.
let oldRecordName = "current"

/// One generic-password item per login, holding the JSON of the `StoredSession`: this device only, after first unlock,
/// never synchronized. The items survive deleting the app, which the reinstall cleanup in `SessionStore` handles.
struct KeychainStore: SessionVault {
    struct Failure: Error, Equatable {
        let status: OSStatus
    }

    let service: String

    init(service: String = (Bundle.main.bundleIdentifier ?? "io.github.geiserx.tgarchive") + ".session") {
        self.service = service
    }

    private var all: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: false,
        ]
    }

    private func query(_ name: String) -> [String: Any] {
        all.merging([kSecAttrAccount as String: name]) { _, new in new }
    }

    /// Asks for the names only, so one item that cannot be read hides no other.
    func names() throws -> [String] {
        var request = all
        request[kSecReturnAttributes as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let items = result as? [[String: Any]] else { throw Failure(status: status) }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
    }

    /// The stored session, or nil. An item that no longer decodes is deleted and reads as nil.
    func load(_ name: String) throws -> StoredSession? {
        var request = query(name)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
        guard let session = try? JSONDecoder().decode(StoredSession.self, from: data) else {
            try delete(name)
            return nil
        }
        return session
    }

    func save(_ session: StoredSession, as name: String) throws {
        let query = query(name)
        let data = try JSONEncoder().encode(session)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let added = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
            guard added == errSecSuccess else { throw Failure(status: added) }
        } else if status != errSecSuccess {
            throw Failure(status: status)
        }
    }

    func delete(_ name: String) throws {
        let status = SecItemDelete(query(name) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
