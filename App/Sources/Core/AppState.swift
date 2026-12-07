//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation
import Observation
import SzkolnyEdziennik

/// Komunikat do wyświetlenia w alercie.
struct AlertItem: Identifiable {
    let id = UUID()
    var title: String
    var message: String
}

/// Globalny stan aplikacji: profile, dane bieżącego profilu, synchronizacja.
@MainActor
@Observable
final class AppState {
    let store = Services.store
    let syncManager = Services.sync

    private(set) var profiles: [Profile] = []
    private(set) var currentProfileId: Int?
    /// Dane bieżącego profilu.
    private(set) var data = ProfileData(profileId: -1)
    private(set) var isSyncing = false
    private(set) var syncProgress: SyncProgress?
    var alert: AlertItem?
    /// Ostrzeżenia z ostatniej synchronizacji (niekrytyczne błędy endpointów).
    private(set) var lastWarnings: [ApiError] = []
    /// Wymagane ponowne logowanie w przeglądarce (np. wygasła autoryzacja OAuth).
    var webLogin: WebLoginRequest?
    @ObservationIgnored private var webLoginFeatures: Set<FeatureType> = []

    /// Ostatnio wybrany profil (zapamiętany między uruchomieniami).
    private var storedProfileId: Int {
        get { UserDefaults.standard.object(forKey: "currentProfileId") as? Int ?? -1 }
        set { UserDefaults.standard.set(newValue, forKey: "currentProfileId") }
    }

    init() {
        reload()
    }

    var profile: Profile? { profiles.first { $0.id == currentProfileId } }

    var gradesManager: GradesManager {
        profile.map { GradesManager(profile: $0) } ?? GradesManager(config: GradesConfig())
    }

    func supports(_ feature: FeatureType) -> Bool { profile?.supports(feature) ?? false }

    // MARK: Profile

    func reload() {
        store.invalidateCache()
        profiles = store.profiles().sorted { $0.id < $1.id }
        if currentProfileId == nil || !profiles.contains(where: { $0.id == currentProfileId }) {
            currentProfileId = profiles.first(where: { $0.id == storedProfileId })?.id ?? profiles.first?.id
        }
        reloadData()
    }

    func reloadData() {
        if let id = currentProfileId {
            data = store.data(id)
        } else {
            data = ProfileData(profileId: -1)
        }
    }

    func switchProfile(_ id: Int) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        currentProfileId = id
        storedProfileId = id
        reloadData()
    }

    func updateProfile(_ body: (inout Profile) -> Void) {
        guard var p = profile else { return }
        body(&p)
        store.saveProfile(p)
        profiles = store.profiles().sorted { $0.id < $1.id }
    }

    func updateData(_ body: (inout ProfileData) -> Void) {
        guard let id = currentProfileId else { return }
        store.updateData(id, body)
        data = store.data(id)
    }

    func addProfiles(loginStore: LoginStore, profiles newProfiles: [Profile]) {
        syncManager.saveFirstLogin(loginStore: loginStore, profiles: newProfiles)
        reload()
        if let first = newProfiles.first { switchProfile(first.id) }
    }

    func removeProfile(_ id: Int) {
        syncManager.removeProfile(id)
        if storedProfileId == id { storedProfileId = -1 }
        currentProfileId = nil
        reload()
    }

    // MARK: Synchronizacja

    /// Synchronizuje bieżący profil.
    func refresh(features: Set<FeatureType> = [], arguments: JSON? = nil, silent: Bool = false) async {
        guard let id = currentProfileId, !isSyncing else { return }
        isSyncing = true
        syncProgress = SyncProgress(fraction: 0, text: "Łączenie z e-dziennikiem…")
        defer {
            isSyncing = false
            syncProgress = nil
        }
        do {
            let result = try await syncManager.sync(profileId: id, features: features, arguments: arguments) { [weak self] p in
                Task { @MainActor in self?.syncProgress = p }
            }
            lastWarnings = result.warnings
            NotificationService.post(result.notifications, multipleProfiles: profiles.count > 1)
        } catch let e as ApiError {
            if case .oauth(let url, let callback, let loginData)? = e.userAction {
                webLoginFeatures = features
                webLogin = WebLoginRequest(url: url, callback: callback, loginData: loginData)
            } else if !silent {
                show(e)
            }
        } catch {
            if !silent { show(error) }
        }
        profiles = store.profiles().sorted { $0.id < $1.id }
        reloadData()
    }

    /// Kończy logowanie w przeglądarce rozpoczęte podczas synchronizacji.
    func finishWebLogin(_ url: URL?) {
        webLogin = nil
        guard let url else { return }
        let features = webLoginFeatures
        Task { await refresh(features: features, arguments: ["oauthCallbackUrl": .string(url.absoluteString)]) }
    }

    /// Wykonuje operację na bieżącym profilu, pokazując błąd w alercie.
    @discardableResult
    func perform<T>(_ op: (SyncManager, Int) async throws -> T) async -> T? {
        guard let id = currentProfileId else { return nil }
        do {
            let r = try await op(syncManager, id)
            reloadData()
            return r
        } catch {
            reloadData()
            show(error)
            return nil
        }
    }

    func show(_ error: Error) {
        let api = error as? ApiError ?? ApiError(.unknown, message: error.localizedDescription)
        if api.code == .cancelled { return }
        alert = AlertItem(title: "Błąd", message: api.errorDescription ?? "Wystąpił nieznany błąd.")
    }

    // MARK: Elementy przeczytane

    func markSeen(_ type: MetadataType, _ id: Int64) {
        guard !data.isSeen(type, id) else { return }
        updateData { $0.setSeen(type, id) }
    }

    func markAllSeen(_ type: MetadataType) {
        guard data.unseenCount(type) > 0 else { return }
        updateData { $0.setAllSeen(type) }
    }

    // MARK: Pomocnicze odczyty

    func subjectName(_ id: Int64?) -> String { data.subject(id)?.longName ?? "Brak przedmiotu" }
    func teacherName(_ id: Int64?) -> String? { data.teacher(id)?.fullName.notBlankOrNil }
    func eventTypeName(_ type: Int64) -> String {
        data.eventType(type)?.name ?? EventType.defaults(profileId: 0).first { $0.id == type }?.name ?? "wydarzenie"
    }
    func eventColor(_ event: Event) -> Int {
        event.color ?? data.eventType(event.type)?.color
            ?? EventType.defaults(profileId: 0).first { $0.id == event.type }?.color ?? Event.colorDefault
    }
}
