//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Odpowiednik `EdziennikTask`: uruchamia operacje modułów e-dzienników
// i zapisuje ich wyniki w `DataStore`.
//

import Foundation

/// Wynik synchronizacji jednego profilu.
public struct SyncResult: Sendable {
    public var profileId: Int
    public var notifications: [AppNotification]
    public var warnings: [ApiError]
}

public final class SyncManager: @unchecked Sendable {
    public let store: DataStore
    /// Sesje HTTP (z ciasteczkami) per dane logowania — współdzielone między operacjami.
    private var clients: [Int: HTTPClient] = [:]
    private let lock = NSLock()

    public init(store: DataStore) {
        self.store = store
    }

    private func client(for loginStore: LoginStore) -> HTTPClient {
        lock.lock(); defer { lock.unlock() }
        if let c = clients[loginStore.id] { return c }
        // przywróć zapisane ciasteczka sesji
        var jar = CookieJar()
        if case .string(let s)? = loginStore.data["_cookies"], let d = s.data(using: .utf8),
           let restored = try? JSONDecoder().decode(CookieJar.self, from: d) {
            jar = restored
        }
        let c = HTTPClient(cookies: jar)
        clients[loginStore.id] = c
        return c
    }

    private func persistCookies(_ http: HTTPClient, into loginStore: inout LoginStore) {
        if let d = try? JSONEncoder().encode(http.cookies), let s = String(data: d, encoding: .utf8) {
            loginStore.data["_cookies"] = .string(s)
        }
    }

    private func provider(_ type: LoginType) throws -> Edziennik {
        guard let p = EdziennikRegistry.make(type) else {
            throw ApiError(.providerMissing, message: "Ten e-dziennik nie jest obsługiwany w tej wersji aplikacji.")
        }
        return p
    }

    // MARK: Pierwsze logowanie

    /// Loguje się i zwraca znalezione profile (jeszcze niezapisane — użytkownik wybiera, które dodać).
    public func firstLogin(type: LoginType, mode: LoginMode, data loginData: JSONDict,
                           onProgress: ((SyncProgress) -> Void)? = nil) async throws -> (LoginStore, [Profile]) {
        let loginStoreId = store.nextLoginStoreId()
        var loginStore = LoginStore(id: loginStoreId, type: type, mode: mode, data: loginData)
        let http = HTTPClient()
        let data = SyncData(profile: nil, loginStore: loginStore, http: http, existing: nil)
        data.onProgress = onProgress
        let provider = try provider(type)
        try await provider.firstLogin(data)
        loginStore = data.loginStore
        persistCookies(http, into: &loginStore)
        guard !data.firstLoginProfiles.isEmpty else { throw ApiError(.loginNoStudents) }
        var nextId = store.nextProfileId()
        let profiles = data.firstLoginProfiles.map { p -> Profile in
            var profile = p
            profile.id = nextId
            profile.loginStoreId = loginStoreId
            nextId += 1
            return profile
        }
        return (loginStore, profiles)
    }

    /// Zapisuje wybrane profile po pierwszym logowaniu.
    public func saveFirstLogin(loginStore: LoginStore, profiles: [Profile]) {
        store.saveLoginStore(loginStore)
        for p in profiles {
            var profile = p
            profile.updateSubname()
            store.saveProfile(profile)
            store.updateData(profile.id) { d in
                if d.eventTypes.isEmpty { d.eventTypes = EventType.defaults(profileId: profile.id) }
            }
        }
        lock.lock()
        clients.removeValue(forKey: loginStore.id)
        lock.unlock()
    }

    // MARK: Wspólne wykonanie operacji

    private func run(profileId: Int, arguments: JSON? = nil, onProgress: ((SyncProgress) -> Void)? = nil,
                     _ body: (Edziennik, SyncData) async throws -> Void) async throws -> (SyncData, [Metadata]) {
        guard let profile = store.profile(profileId) else { throw ApiError(.profileMissing) }
        guard var loginStore = store.loginStore(profile.loginStoreId) else { throw ApiError(.loginStoreMissing) }
        // powrót z logowania w przeglądarce (ApiError.userAction) podczas synchronizacji
        if let callbackUrl = arguments?.getString("oauthCallbackUrl")?.notBlankOrNil {
            loginStore.putLoginData("oauthCallbackUrl", callbackUrl)
        }
        let provider = try provider(profile.loginStoreType)
        let http = client(for: loginStore)
        let existing = store.data(profileId)
        let data = SyncData(profile: profile, loginStore: loginStore, http: http, existing: existing, arguments: arguments)
        data.onProgress = onProgress

        var thrown: Error?
        do {
            try await body(provider, data)
        } catch {
            thrown = error
        }
        // Zapis nawet po błędzie — dane z udanych endpointów nie przepadną (jak `Data.cancel()` na Androidzie).
        var newLoginStore = data.loginStore
        persistCookies(http, into: &newLoginStore)
        store.saveLoginStore(newLoginStore)
        if var p = data.profile {
            p.updateSubname()
            store.saveProfile(p)
        }
        let newMetadata = store.updateData(profileId) { $0.apply(data) }
        if let thrown { throw thrown }
        return (data, newMetadata)
    }

    // MARK: Synchronizacja

    /// Synchronizuje profil. `features` puste = pełna synchronizacja.
    @discardableResult
    public func sync(profileId: Int, features: Set<FeatureType> = [], arguments: JSON? = nil,
                     onProgress: ((SyncProgress) -> Void)? = nil) async throws -> SyncResult {
        let (data, newMetadata) = try await run(profileId: profileId, arguments: arguments, onProgress: onProgress) { provider, data in
            data.requestedFeatures = features
            try await provider.sync(data, features: features)
            if var p = data.profile {
                if features.isEmpty { p.lastFullSync = currentTimeMillis() }
                // pierwsza synchronizacja — od teraz nowe dane będą powiadamiane
                p.empty = false
                data.profile = p
            }
        }
        let profile = store.profile(profileId)
        let notifications = profile.map {
            NotificationBuilder.build(profile: $0, data: store.data(profileId), newMetadata: newMetadata)
        } ?? []
        if !notifications.isEmpty {
            store.updateData(profileId) { d in
                for m in newMetadata {
                    var mm = m
                    mm.notified = true
                    d.metadata[m.key] = mm
                }
            }
        }
        return SyncResult(profileId: profileId, notifications: notifications, warnings: data.warnings)
    }

    /// Synchronizuje wszystkie profile z włączoną synchronizacją.
    public func syncAll(onProgress: ((Int, SyncProgress) -> Void)? = nil) async -> [Result<SyncResult, Error>] {
        var results: [Result<SyncResult, Error>] = []
        for p in store.profiles() where p.syncEnabled && !p.archived {
            do {
                let r = try await sync(profileId: p.id) { onProgress?(p.id, $0) }
                results.append(.success(r))
            } catch {
                results.append(.failure(error))
            }
        }
        return results
    }

    // MARK: Operacje dodatkowe

    public func getMessage(profileId: Int, message: Message) async throws -> Message {
        _ = try await run(profileId: profileId) { provider, data in
            try await provider.getMessage(data, message: message)
        }
        let d = store.data(profileId)
        let msg = d.messages.first { $0.id == message.id } ?? message
        store.updateData(profileId) { $0.setSeen(.message, message.id) }
        return msg
    }

    public func sendMessage(profileId: Int, recipients: [Teacher], subject: String, text: String) async throws {
        _ = try await run(profileId: profileId) { provider, data in
            try await provider.sendMessage(data, recipients: recipients, subject: subject, text: text)
        }
    }

    public func getRecipientList(profileId: Int) async throws -> [Teacher] {
        _ = try await run(profileId: profileId) { provider, data in
            try await provider.getRecipientList(data)
            if var p = data.profile {
                p.lastReceiversSync = currentTimeMillis()
                data.profile = p
            }
        }
        return store.data(profileId).teachers
    }

    public func getAnnouncement(profileId: Int, announcement: Announcement) async throws -> Announcement {
        _ = try await run(profileId: profileId) { provider, data in
            try await provider.getAnnouncement(data, announcement: announcement)
        }
        store.updateData(profileId) { $0.setSeen(.announcement, announcement.id) }
        return store.data(profileId).announcements.first { $0.id == announcement.id } ?? announcement
    }

    public func markAllAnnouncementsAsRead(profileId: Int) async throws {
        _ = try await run(profileId: profileId) { provider, data in
            try await provider.markAllAnnouncementsAsRead(data)
        }
        store.updateData(profileId) { $0.setAllSeen(.announcement) }
    }

    public func getEvent(profileId: Int, event: Event) async throws -> Event {
        _ = try await run(profileId: profileId) { provider, data in
            try await provider.getEvent(data, event: event)
        }
        return store.data(profileId).events.first { $0.id == event.id } ?? event
    }

    public func getAttachment(profileId: Int, owner: AttachmentOwner, attachmentId: Int64, attachmentName: String) async throws -> URL {
        let (data, _) = try await run(profileId: profileId) { provider, data in
            try await provider.getAttachment(data, owner: owner, attachmentId: attachmentId, attachmentName: attachmentName)
        }
        guard let file = data.downloadedFile else { throw ApiError(.fileDownload) }
        return file
    }

    /// Wylogowanie: usuwa profil i (jeśli nieużywane) dane logowania.
    public func removeProfile(_ profileId: Int) {
        if let p = store.profile(profileId) {
            lock.lock()
            clients.removeValue(forKey: p.loginStoreId)
            lock.unlock()
        }
        store.deleteProfile(profileId)
    }
}
