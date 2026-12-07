//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation

/// Kod błędu. Wspólne kody są zdefiniowane poniżej; moduły e-dzienników mogą dodawać własne
/// w rozszerzeniach (np. `static let librusPortalInvalidLogin = ErrorCode("LIBRUS_PORTAL_INVALID_LOGIN")`).
public struct ErrorCode: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
    public var description: String { rawValue }

    // Ogólne
    public static let unknown: ErrorCode = "UNKNOWN"
    public static let cancelled: ErrorCode = "CANCELLED"
    public static let notSupported: ErrorCode = "NOT_SUPPORTED"
    public static let noInternet: ErrorCode = "NO_INTERNET"
    public static let timeout: ErrorCode = "TIMEOUT"
    public static let network: ErrorCode = "NETWORK"
    public static let invalidUrl: ErrorCode = "INVALID_URL"
    public static let invalidResponse: ErrorCode = "INVALID_RESPONSE"
    public static let maintenance: ErrorCode = "MAINTENANCE"
    public static let serverError: ErrorCode = "SERVER_ERROR"
    public static let fileDownload: ErrorCode = "FILE_DOWNLOAD"
    public static let profileMissing: ErrorCode = "PROFILE_MISSING"
    public static let loginStoreMissing: ErrorCode = "LOGIN_STORE_MISSING"
    public static let providerMissing: ErrorCode = "PROVIDER_MISSING"
    // Logowanie
    public static let loginDataMissing: ErrorCode = "LOGIN_DATA_MISSING"
    public static let loginInvalidCredentials: ErrorCode = "LOGIN_INVALID_CREDENTIALS"
    public static let loginAccountLocked: ErrorCode = "LOGIN_ACCOUNT_LOCKED"
    public static let loginNoStudents: ErrorCode = "LOGIN_NO_STUDENTS"
    public static let loginCaptchaRequired: ErrorCode = "LOGIN_CAPTCHA_REQUIRED"
    public static let loginTokenExpired: ErrorCode = "LOGIN_TOKEN_EXPIRED"
    public static let loginMethodNotSatisfied: ErrorCode = "LOGIN_METHOD_NOT_SATISFIED"
    public static let loginOther: ErrorCode = "LOGIN_OTHER"
    /// Wymagane logowanie w przeglądarce — patrz `ApiError.userAction`.
    public static let loginUserActionRequired: ErrorCode = "LOGIN_USER_ACTION_REQUIRED"
    // Dane
    public static let timetableNotPublic: ErrorCode = "TIMETABLE_NOT_PUBLIC"
    public static let accessDenied: ErrorCode = "ACCESS_DENIED"
    public static let messageNotFound: ErrorCode = "MESSAGE_NOT_FOUND"
    public static let messageSendFailed: ErrorCode = "MESSAGE_SEND_FAILED"
}

/// Akcja, którą musi wykonać użytkownik, aby kontynuować logowanie.
public enum UserAction: Sendable, Hashable {
    /// Otwórz `url` w przeglądarce (ASWebAuthenticationSession). Po przekierowaniu na adres ze schematem
    /// `callbackScheme` aplikacja wywołuje ponownie `firstLogin` z danymi `loginData`, uzupełnionymi
    /// o pełny adres przekierowania pod kluczem `oauthCallbackUrl`.
    case oauth(url: String, callbackScheme: String, loginData: JSONDict)
}

/// Błąd zgłaszany przez API e-dziennika lub warstwę synchronizacji.
public struct ApiError: Error, LocalizedError, CustomStringConvertible, Sendable {
    public var code: ErrorCode
    public var message: String?
    /// Fragment odpowiedzi serwera (do zgłoszeń błędów).
    public var response: String?
    /// Moduł/endpoint, w którym wystąpił błąd.
    public var tag: String?
    /// Czy błąd jest krytyczny (przerywa całą synchronizację).
    public var isCritical: Bool
    /// Akcja wymagana od użytkownika (np. logowanie w przeglądarce).
    public var userAction: UserAction?

    public init(_ code: ErrorCode, message: String? = nil, response: String? = nil, tag: String? = nil, isCritical: Bool = true,
                userAction: UserAction? = nil) {
        self.userAction = userAction
        self.code = code
        self.message = message
        self.response = response.map { String($0.prefix(4000)) }
        self.tag = tag
        self.isCritical = isCritical
    }

    public var errorDescription: String? { message ?? ApiError.defaultMessage(for: code) }
    public var description: String { "[\(code)\(tag.map { " @ \($0)" } ?? "")] \(errorDescription ?? "")" }

    public static func defaultMessage(for code: ErrorCode) -> String {
        switch code {
        case .cancelled: return "Anulowano."
        case .notSupported: return "Ta funkcja nie jest obsługiwana przez ten e-dziennik."
        case .noInternet: return "Brak połączenia z internetem."
        case .timeout: return "Serwer e-dziennika nie odpowiada."
        case .maintenance: return "E-dziennik jest w trakcie prac serwisowych. Spróbuj ponownie później."
        case .serverError: return "Wystąpił błąd serwera e-dziennika."
        case .invalidResponse: return "Otrzymano nieprawidłową odpowiedź z e-dziennika."
        case .loginInvalidCredentials: return "Nieprawidłowy login lub hasło."
        case .loginAccountLocked: return "Konto zostało zablokowane."
        case .loginNoStudents: return "Na tym koncie nie znaleziono żadnych uczniów."
        case .loginCaptchaRequired: return "E-dziennik wymaga rozwiązania CAPTCHA. Zaloguj się przez przeglądarkę i spróbuj ponownie."
        case .loginTokenExpired: return "Sesja wygasła. Zaloguj się ponownie."
        case .loginDataMissing: return "Brak danych logowania."
        case .timetableNotPublic: return "Plan lekcji nie został jeszcze opublikowany."
        case .accessDenied: return "Brak dostępu do tych danych."
        case .fileDownload: return "Nie udało się pobrać pliku."
        default: return "Wystąpił błąd (\(code.rawValue))."
        }
    }

    /// Mapuje kod HTTP na błąd.
    public static func fromHTTP(_ response: HTTPResponse, tag: String? = nil) -> ApiError {
        switch response.status {
        case 401, 403: return ApiError(.accessDenied, response: response.text, tag: tag)
        case 502, 503, 504: return ApiError(.maintenance, response: response.text, tag: tag)
        case 500...599: return ApiError(.serverError, message: "Błąd serwera (HTTP \(response.status))", response: response.text, tag: tag)
        default: return ApiError(.invalidResponse, message: "Nieoczekiwana odpowiedź (HTTP \(response.status))", response: response.text, tag: tag)
        }
    }
}
