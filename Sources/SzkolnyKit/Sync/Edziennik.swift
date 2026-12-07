//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Interfejs modułu e-dziennika (odpowiednik `EdziennikInterface`).
// Każda metoda otrzymuje `SyncData` — zapisuje do niego pobrane dane oraz aktualizuje
// `data.loginStore` / `data.profile` (tokeny, identyfikatory). `SyncManager` zapisuje wszystko po zakończeniu.
//

import Foundation

/// Właściciel załącznika.
public enum AttachmentOwner: Sendable, Hashable {
    case message(Message)
    case event(Event)
}

/// Pole formularza logowania.
public struct LoginField: Sendable, Hashable, Identifiable {
    /// Rodzaj pola. `toggle` — przełącznik; wartość w danych logowania to `"true"` lub `"false"`.
    public enum Kind: Sendable, Hashable { case text, email, password, number, pin, url, toggle, hidden }
    public var key: String
    public var title: String
    public var hint: String?
    public var kind: Kind
    public var isRequired: Bool
    public var defaultValue: String?
    /// Wyrażenie regularne do walidacji (cały tekst).
    public var validationRegex: String?
    public var id: String { key }

    public init(key: String, title: String, hint: String? = nil, kind: Kind = .text, isRequired: Bool = true,
                defaultValue: String? = nil, validationRegex: String? = nil) {
        self.key = key
        self.title = title
        self.hint = hint
        self.kind = kind
        self.isRequired = isRequired
        self.defaultValue = defaultValue
        self.validationRegex = validationRegex
    }
}

/// Opis sposobu logowania prezentowany w aplikacji.
public struct LoginModeInfo: Sendable, Hashable, Identifiable {
    public var mode: LoginMode
    public var name: String
    public var description: String?
    public var fields: [LoginField]
    /// Adres strony do logowania przez przeglądarkę (OAuth) — jeśli wymagane.
    public var oauthURL: String?
    /// Schemat/fragment adresu przekierowania kończącego OAuth.
    public var oauthCallbackPrefix: String?
    public var isRecommended: Bool
    public var id: Int { mode.rawValue }

    public init(mode: LoginMode, name: String, description: String? = nil, fields: [LoginField],
                oauthURL: String? = nil, oauthCallbackPrefix: String? = nil, isRecommended: Bool = false) {
        self.mode = mode
        self.name = name
        self.description = description
        self.fields = fields
        self.oauthURL = oauthURL
        self.oauthCallbackPrefix = oauthCallbackPrefix
        self.isRecommended = isRecommended
    }
}

/// Moduł e-dziennika.
public protocol Edziennik: AnyObject {
    init()

    static var loginType: LoginType { get }
    /// Sposoby logowania (formularze) obsługiwane przez moduł.
    static var loginModes: [LoginModeInfo] { get }

    /// Pierwsze logowanie: weryfikuje dane z `data.loginStore` i tworzy profile w `data.firstLoginProfiles`.
    /// ID profili zostaną nadane przez `SyncManager` — moduł może ustawić dowolne.
    func firstLogin(_ data: SyncData) async throws

    /// Synchronizacja wybranych funkcji (`features` puste = wszystkie).
    func sync(_ data: SyncData, features: Set<FeatureType>) async throws

    /// Pobiera pełną treść wiadomości (aktualizuje `data.messages` / `data.messageRecipients`).
    func getMessage(_ data: SyncData, message: Message) async throws

    /// Wysyła wiadomość.
    func sendMessage(_ data: SyncData, recipients: [Teacher], subject: String, text: String) async throws

    /// Pobiera listę możliwych odbiorców wiadomości (aktualizuje `data.teachers`).
    func getRecipientList(_ data: SyncData) async throws

    /// Pobiera pełną treść ogłoszenia (i oznacza je jako przeczytane).
    func getAnnouncement(_ data: SyncData, announcement: Announcement) async throws

    func markAllAnnouncementsAsRead(_ data: SyncData) async throws

    /// Pobiera pełną treść wydarzenia / zadania domowego.
    func getEvent(_ data: SyncData, event: Event) async throws

    /// Pobiera załącznik i zapisuje adres pliku w `data.downloadedFile`.
    func getAttachment(_ data: SyncData, owner: AttachmentOwner, attachmentId: Int64, attachmentName: String) async throws
}

public extension Edziennik {
    func getMessage(_ data: SyncData, message: Message) async throws { throw ApiError(.notSupported) }
    func sendMessage(_ data: SyncData, recipients: [Teacher], subject: String, text: String) async throws { throw ApiError(.notSupported) }
    func getRecipientList(_ data: SyncData) async throws { throw ApiError(.notSupported) }
    func getAnnouncement(_ data: SyncData, announcement: Announcement) async throws {}
    func markAllAnnouncementsAsRead(_ data: SyncData) async throws {}
    func getEvent(_ data: SyncData, event: Event) async throws {}
    func getAttachment(_ data: SyncData, owner: AttachmentOwner, attachmentId: Int64, attachmentName: String) async throws {
        throw ApiError(.notSupported)
    }
}

/// Rejestr modułów e-dzienników.
public enum EdziennikRegistry {
    private static let lock = NSLock()
    private static var types: [LoginType: Edziennik.Type] = [.demo: DemoEdziennik.self]

    public static func register(_ type: Edziennik.Type) {
        lock.lock(); defer { lock.unlock() }
        types[type.loginType] = type
    }

    public static func type(for loginType: LoginType) -> Edziennik.Type? {
        lock.lock(); defer { lock.unlock() }
        return types[loginType]
    }

    public static func make(_ loginType: LoginType) -> Edziennik? { type(for: loginType)?.init() }

    public static var registered: [LoginType] {
        lock.lock(); defer { lock.unlock() }
        return LoginType.allCases.filter { types[$0] != nil }
    }
}
