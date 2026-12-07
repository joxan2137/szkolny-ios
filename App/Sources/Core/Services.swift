//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation
import Security
import SzkolnyEdziennik

/// Wspólne usługi (magazyn danych + menedżer synchronizacji) — używane przez UI i synchronizację w tle.
enum Services {
    static let store: DataStore = {
        SzkolnyEdziennik.registerAll()
        return DataStore(directory: DataStore.defaultDirectory, secrets: KeychainSecretStore())
    }()
    static let sync = SyncManager(store: store)
}

/// Dane logowania przechowywane w pęku kluczy iOS.
final class KeychainSecretStore: SecretStore, @unchecked Sendable {
    private let service: String

    init(service: String = (Bundle.main.bundleIdentifier ?? "szkolny") + ".loginstore") {
        self.service = service
    }

    private func baseQuery(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    func load(key: String) -> Data? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    func save(key: String, data: Data) {
        let query = baseQuery(key)
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            // dostępne po pierwszym odblokowaniu — wymagane przez synchronizację w tle
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add.merge(attrs) { $1 }
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    func delete(key: String) {
        SecItemDelete(baseQuery(key) as CFDictionary)
    }
}
