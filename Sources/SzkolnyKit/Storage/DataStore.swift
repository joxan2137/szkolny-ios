//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation

/// Magazyn sekretów (danych logowania). Na iOS implementowany przez pęk kluczy.
public protocol SecretStore: AnyObject, Sendable {
    func load(key: String) -> Data?
    func save(key: String, data: Data)
    func delete(key: String)
}

/// Prosty magazyn sekretów w pliku — do testów i platform bez pęku kluczy.
public final class FileSecretStore: SecretStore, @unchecked Sendable {
    private let directory: URL
    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    private func url(_ key: String) -> URL { directory.appendingPathComponent("secret-\(key).json") }
    public func load(key: String) -> Data? { try? Data(contentsOf: url(key)) }
    public func save(key: String, data: Data) { try? data.write(to: url(key), options: .atomic) }
    public func delete(key: String) { try? FileManager.default.removeItem(at: url(key)) }
}

/// Trwały magazyn danych aplikacji: profile (plik), dane logowania (sekrety) i dane profili (pliki).
public final class DataStore: @unchecked Sendable {
    public let directory: URL
    private let secrets: SecretStore
    private let lock = NSRecursiveLock()
    private var cachedProfiles: [Profile]?
    private var cachedData: [Int: ProfileData] = [:]

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = []
        return e
    }()
    private let decoder = JSONDecoder()

    public init(directory: URL, secrets: SecretStore) {
        self.directory = directory
        self.secrets = secrets
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Domyślny katalog danych aplikacji (Application Support/Szkolny).
    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Szkolny", isDirectory: true)
    }

    private var profilesURL: URL { directory.appendingPathComponent("profiles.json") }
    private func dataURL(_ profileId: Int) -> URL { directory.appendingPathComponent("profile-\(profileId).json") }

    // MARK: Profile

    public func profiles() -> [Profile] {
        lock.lock(); defer { lock.unlock() }
        if let cachedProfiles { return cachedProfiles }
        let list = (try? Data(contentsOf: profilesURL)).flatMap { try? decoder.decode([Profile].self, from: $0) } ?? []
        cachedProfiles = list
        return list
    }

    public func profile(_ id: Int) -> Profile? { profiles().first { $0.id == id } }

    public func saveProfile(_ profile: Profile) {
        lock.lock(); defer { lock.unlock() }
        var list = profiles()
        if let i = list.firstIndex(where: { $0.id == profile.id }) {
            list[i] = profile
        } else {
            list.append(profile)
        }
        writeProfiles(list)
    }

    private func writeProfiles(_ list: [Profile]) {
        cachedProfiles = list
        if let data = try? encoder.encode(list) {
            try? data.write(to: profilesURL, options: .atomic)
        }
    }

    /// Usuwa profil, jego dane, a gdy dane logowania nie są już używane — także je.
    public func deleteProfile(_ id: Int) {
        lock.lock(); defer { lock.unlock() }
        let list = profiles()
        guard let profile = list.first(where: { $0.id == id }) else { return }
        let remaining = list.filter { $0.id != id }
        writeProfiles(remaining)
        cachedData.removeValue(forKey: id)
        try? FileManager.default.removeItem(at: dataURL(id))
        if !remaining.contains(where: { $0.loginStoreId == profile.loginStoreId }) {
            secrets.delete(key: "loginStore-\(profile.loginStoreId)")
        }
    }

    /// Następne wolne ID profilu / danych logowania.
    public func nextProfileId() -> Int { (profiles().map(\.id).max() ?? 0) + 1 }
    public func nextLoginStoreId() -> Int { max(nextProfileId(), (profiles().map(\.loginStoreId).max() ?? 0) + 1) }

    // MARK: Dane logowania

    public func loginStore(_ id: Int) -> LoginStore? {
        guard let data = secrets.load(key: "loginStore-\(id)") else { return nil }
        return try? decoder.decode(LoginStore.self, from: data)
    }

    public func saveLoginStore(_ store: LoginStore) {
        if let data = try? encoder.encode(store) {
            secrets.save(key: "loginStore-\(store.id)", data: data)
        }
    }

    // MARK: Dane profilu

    public func data(_ profileId: Int) -> ProfileData {
        lock.lock(); defer { lock.unlock() }
        if let d = cachedData[profileId] { return d }
        let d = (try? Data(contentsOf: dataURL(profileId))).flatMap { try? decoder.decode(ProfileData.self, from: $0) }
            ?? ProfileData(profileId: profileId)
        cachedData[profileId] = d
        return d
    }

    public func saveData(_ data: ProfileData) {
        lock.lock(); defer { lock.unlock() }
        cachedData[data.profileId] = data
        if let encoded = try? encoder.encode(data) {
            try? encoded.write(to: dataURL(data.profileId), options: .atomic)
        }
    }

    /// Modyfikuje dane profilu atomowo i zapisuje je.
    @discardableResult
    public func updateData<T>(_ profileId: Int, _ body: (inout ProfileData) throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        var d = data(profileId)
        let result = try body(&d)
        saveData(d)
        return result
    }

    /// Czyści pamięć podręczną (np. po przywróceniu kopii).
    public func invalidateCache() {
        lock.lock(); defer { lock.unlock() }
        cachedProfiles = nil
        cachedData.removeAll()
    }

    /// Usuwa wszystkie dane aplikacji.
    public func wipe() {
        lock.lock(); defer { lock.unlock() }
        for p in profiles() {
            secrets.delete(key: "loginStore-\(p.loginStoreId)")
        }
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        invalidateCache()
    }
}
