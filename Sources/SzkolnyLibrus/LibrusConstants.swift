//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Stałe modułu Librus (adresy, identyfikatory klientów, numery endpointów, kody błędów).
// Odpowiednik fragmentów `Constants.kt`, `Errors.kt` i `LibrusFeatures.kt`.
//

import Foundation
import SzkolnyKit

enum LibrusConst {
    /// `SYSTEM_USER_AGENT + "LibrusMobileApp"` — serwery Librusa widzą to samo, co z aplikacji na Androida.
    static let userAgent = "Dalvik/2.1.0 (Linux; U; Android 14; Pixel 8 Build/AP2A.240805.005)LibrusMobileApp"
    static let synergiaUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Gecko/20100101 Firefox/62.0"

    static let clientId = "VaItV6oRutdo8fnjJwysnTjVlvaswf52ZqmXsJGP"
    static let redirectURL = "app://librus"
    static let callbackScheme = "app"
    static let authorizeURL = "https://portal.librus.pl/konto-librus/redirect/dru"
    static let loginURL = "https://portal.librus.pl/konto-librus/login/action"
    static let tokenURL = "https://portal.librus.pl/oauth2/access_token"
    static let requestedWithHeader = "pl.librus.synergiaDru2"

    static let portalURL = "https://portal.librus.pl/api"
    /// + login konta Synergia
    static let accountURL = "/v3/SynergiaAccounts/fresh/"
    static let accountsURL = "/v3/SynergiaAccounts"

    static let apiURL = "https://api.librus.pl/2.0"
    static let apiTokenURL = "https://api.librus.pl/OAuth/Token"
    static let apiTokenJstURL = "https://api.librus.pl/OAuth/TokenJST"
    static let apiAuthorization = "Mjg6ODRmZGQzYTg3YjAzZDNlYTZmZmU3NzdiNThiMzMyYjE="
    static let apiSecretJst = "18b7c1ee08216f636a1b1a2440e68398"
    static let apiClientIdJst = "59"

    static let synergiaHost = "synergia.librus.pl"
    static let synergiaURL = "https://synergia.librus.pl"
    static let synergiaTokenLoginURL = "https://synergia.librus.pl/loguj/token/TOKEN/przenies"
    static let synergiaMessagesLoginURL = "https://synergia.librus.pl/wiadomosci2"
    static let synergiaHomeworkAttachmentURL = "https://synergia.librus.pl/homework/downloadFile"
    static let synergiaMessagesAttachmentURL = "https://synergia.librus.pl/wiadomosci/pobierz_zalacznik"

    static let messagesHost = "wiadomosci.librus.pl"
    static let messagesURL = "https://wiadomosci.librus.pl/module"
    static let sandboxURL = "https://sandbox.librus.pl/index.php?action="

    static let portalHost = "portal.librus.pl"

    // Czas (sekundy)
    static let minute: Int64 = 60
    static let hour: Int64 = 60 * minute
    static let day: Int64 = 24 * hour
    static let week: Int64 = 7 * day
    static let month: Int64 = 30 * day

    /// Kolor „niebieski” z Androida (`Color.BLUE`).
    static let colorBlue = Colors.argb(0x0000FF)

    /// Kolory Librusa wg identyfikatora (`DataLibrus.getColor`).
    static func color(_ id: Int?) -> Int {
        let table: [Int: UInt32] = [
            1: 0xF0E68C, 2: 0x87CEFA, 3: 0xB0C4DE, 4: 0xF0F8FF, 5: 0xF0FFFF, 6: 0xF5F5DC, 7: 0xFFEBCD, 8: 0xFFF8DC,
            9: 0xA9A9A9, 10: 0xBDB76B, 11: 0x8FBC8F, 12: 0xDCDCDC, 13: 0xDAA520, 14: 0xE6E6FA, 15: 0xFFA07A,
            16: 0x32CD32, 17: 0x66CDAA, 18: 0x66CDAA, 19: 0xC0C0C0, 20: 0xD2B48C, 21: 0x3333FF, 22: 0x7B68EE,
            23: 0xBA55D3, 24: 0xFFB6C1, 25: 0xFF1493, 26: 0xDC143C, 27: 0xFF0000, 28: 0xFF8C00, 29: 0xFFD700,
            30: 0xADFF2F, 31: 0x7CFC00,
        ]
        return Colors.argb(id.flatMap { table[$0] } ?? 0x2196F3)
    }
}

// MARK: - Endpointy

enum LibrusEndpoint {
    static let apiMe = 1001
    static let apiSchools = 1002
    static let apiClasses = 1003
    static let apiVirtualClasses = 1004
    static let apiUnits = 1005
    static let apiUsers = 1006
    static let apiSubjects = 1007
    static let apiClassrooms = 1008
    static let apiLessons = 1009
    static let apiPushConfig = 1010
    static let apiTimetables = 1015
    static let apiSubstitutions = 1016
    static let apiNormalGradeCategories = 1021
    static let apiPointGradeCategories = 1022
    static let apiDescriptiveGradeCategories = 1023
    static let apiTextGradeCategories = 1024
    static let apiDescriptiveTextGradeCategories = 1025
    static let apiBehaviourGradeCategories = 1026
    static let apiBehaviourGradeComments = 1027
    static let apiNormalGradeComments = 1030
    static let apiNormalGrades = 1031
    static let apiPointGrades = 1032
    static let apiDescriptiveGrades = 1033
    static let apiTextGrades = 1034
    static let apiDescriptiveTextGrades = 1035
    static let apiBehaviourGrades = 1036
    static let apiEventTypes = 1040
    static let apiEvents = 1041
    static let apiHomework = 1050
    static let apiLuckyNumber = 1060
    static let apiNoticeTypes = 1070
    static let apiNotices = 1071
    static let apiAttendanceTypes = 1080
    static let apiAttendances = 1081
    static let apiAnnouncements = 1090
    static let apiPtMeetings = 1100
    static let apiTeacherFreeDayTypes = 1109
    static let apiTeacherFreeDays = 1110
    static let apiSchoolFreeDays = 1120
    static let apiClassFreeDays = 1130
    static let synergiaInfo = 2010
    static let synergiaGrades = 2020
    static let synergiaHomework = 2030
    static let synergiaMessagesReceived = 2040
    static let synergiaMessagesSent = 2050
    static let messagesReceived = 3010
    static let messagesSent = 3020
    static let messagesTrash = 3030

    /// Opis postępu dla endpointu.
    static func progressText(_ id: Int) -> String {
        switch id {
        case apiMe, synergiaInfo: return "Informacje o uczniu…"
        case apiSchools: return "Informacje o szkole…"
        case apiClasses: return "Klasa…"
        case apiVirtualClasses: return "Zespoły…"
        case apiUnits: return "Jednostki…"
        case apiUsers: return "Nauczyciele…"
        case apiSubjects: return "Przedmioty…"
        case apiClassrooms: return "Sale…"
        case apiLessons: return "Lekcje…"
        case apiTimetables: return "Plan lekcji…"
        case apiNormalGradeCategories, apiPointGradeCategories, apiDescriptiveGradeCategories, apiTextGradeCategories,
             apiBehaviourGradeCategories:
            return "Kategorie ocen…"
        case apiNormalGradeComments, apiBehaviourGradeComments: return "Komentarze ocen…"
        case apiNormalGrades: return "Oceny…"
        case apiPointGrades: return "Oceny punktowe…"
        case apiDescriptiveGrades, apiTextGrades: return "Oceny opisowe…"
        case apiBehaviourGrades: return "Oceny z zachowania…"
        case apiEventTypes: return "Kategorie wydarzeń…"
        case apiEvents: return "Wydarzenia…"
        case apiHomework, synergiaHomework: return "Zadania domowe…"
        case apiLuckyNumber: return "Szczęśliwy numerek…"
        case apiNoticeTypes: return "Kategorie uwag…"
        case apiNotices: return "Uwagi…"
        case apiAttendanceTypes: return "Rodzaje obecności…"
        case apiAttendances: return "Frekwencja…"
        case apiAnnouncements: return "Ogłoszenia…"
        case apiPtMeetings: return "Zebrania z rodzicami…"
        case apiTeacherFreeDays: return "Nieobecności nauczycieli…"
        case messagesReceived, synergiaMessagesReceived: return "Wiadomości odebrane…"
        case messagesSent, synergiaMessagesSent: return "Wiadomości wysłane…"
        default: return "Synchronizacja…"
        }
    }
}

// MARK: - Kody błędów

public extension ErrorCode {
    // Portal (konto LIBRUS Rodzina)
    static let librusPortalAccessDenied: ErrorCode = "LIBRUS_PORTAL_ACCESS_DENIED"
    static let librusPortalApiDisabled: ErrorCode = "LIBRUS_PORTAL_API_DISABLED"
    static let librusPortalSynergiaDisconnected: ErrorCode = "LIBRUS_PORTAL_SYNERGIA_DISCONNECTED"
    static let librusPortalSynergiaNotFound: ErrorCode = "LIBRUS_PORTAL_SYNERGIA_NOT_FOUND"
    static let librusPortalOther: ErrorCode = "LIBRUS_PORTAL_OTHER"
    static let librusPortalSynergiaTokenMissing: ErrorCode = "LIBRUS_PORTAL_SYNERGIA_TOKEN_MISSING"
    static let librusPortalNotActivated: ErrorCode = "LIBRUS_PORTAL_NOT_ACTIVATED"
    static let librusPortalActionError: ErrorCode = "LIBRUS_PORTAL_ACTION_ERROR"
    static let librusPortalCsrfMissing: ErrorCode = "LIBRUS_PORTAL_CSRF_MISSING"
    static let librusPortalCsrfExpired: ErrorCode = "LIBRUS_PORTAL_CSRF_EXPIRED"
    static let librusPortalCodeExpired: ErrorCode = "LIBRUS_PORTAL_CODE_EXPIRED"
    static let librusPortalCodeRevoked: ErrorCode = "LIBRUS_PORTAL_CODE_REVOKED"
    static let librusPortalNoClientId: ErrorCode = "LIBRUS_PORTAL_NO_CLIENT_ID"
    static let librusPortalNoCode: ErrorCode = "LIBRUS_PORTAL_NO_CODE"
    static let librusPortalNoRefresh: ErrorCode = "LIBRUS_PORTAL_NO_REFRESH"
    static let librusPortalNoRedirect: ErrorCode = "LIBRUS_PORTAL_NO_REDIRECT"
    static let librusPortalUnsupportedGrant: ErrorCode = "LIBRUS_PORTAL_UNSUPPORTED_GRANT"
    static let librusPortalInvalidClientId: ErrorCode = "LIBRUS_PORTAL_INVALID_CLIENT_ID"
    static let librusPortalRefreshInvalid: ErrorCode = "LIBRUS_PORTAL_REFRESH_INVALID"
    static let librusPortalRefreshRevoked: ErrorCode = "LIBRUS_PORTAL_REFRESH_REVOKED"
    static let librusPortalLoginOther: ErrorCode = "LIBRUS_PORTAL_LOGIN_OTHER"
    // API — logowanie
    static let librusApiConnectionProblems: ErrorCode = "LIBRUS_API_CONNECTION_PROBLEMS"
    static let librusApiInvalidClient: ErrorCode = "LIBRUS_API_INVALID_CLIENT"
    static let librusApiRegAcceptNeeded: ErrorCode = "LIBRUS_API_REG_ACCEPT_NEEDED"
    static let librusApiChangePasswordError: ErrorCode = "LIBRUS_API_CHANGE_PASSWORD_ERROR"
    static let librusApiPasswordChangeRequired: ErrorCode = "LIBRUS_API_PASSWORD_CHANGE_REQUIRED"
    static let librusApiInvalidRequest: ErrorCode = "LIBRUS_API_INVALID_REQUEST"
    static let librusApiLoginOther: ErrorCode = "LIBRUS_API_LOGIN_OTHER"
    // API — dane
    static let librusApiTokenExpired: ErrorCode = "LIBRUS_API_TOKEN_EXPIRED"
    static let librusApiInsufficientScopes: ErrorCode = "LIBRUS_API_INSUFFICIENT_SCOPES"
    static let librusApiAccessDenied: ErrorCode = "LIBRUS_API_ACCESS_DENIED"
    static let librusApiResourceNotFound: ErrorCode = "LIBRUS_API_RESOURCE_NOT_FOUND"
    static let librusApiDataNotFound: ErrorCode = "LIBRUS_API_DATA_NOT_FOUND"
    static let librusApiResourceAccessDenied: ErrorCode = "LIBRUS_API_RESOURCE_ACCESS_DENIED"
    static let librusApiInvalidRequestParams: ErrorCode = "LIBRUS_API_INVALID_REQUEST_PARAMS"
    static let librusApiIncorrectEndpoint: ErrorCode = "LIBRUS_API_INCORRECT_ENDPOINT"
    static let librusApiLuckyNumberNotActive: ErrorCode = "LIBRUS_API_LUCKY_NUMBER_NOT_ACTIVE"
    static let librusApiNotesNotActive: ErrorCode = "LIBRUS_API_NOTES_NOT_ACTIVE"
    static let librusApiNoticeboardProblem: ErrorCode = "LIBRUS_API_NOTICEBOARD_PROBLEM"
    static let librusApiDeviceRegistered: ErrorCode = "LIBRUS_API_DEVICE_REGISTERED"
    static let librusApiOther: ErrorCode = "LIBRUS_API_OTHER"
    // Synergia (strona WWW)
    static let librusSynergiaNoToken: ErrorCode = "LIBRUS_SYNERGIA_NO_TOKEN"
    static let librusSynergiaTokenInvalid: ErrorCode = "LIBRUS_SYNERGIA_TOKEN_INVALID"
    static let librusSynergiaNoSessionId: ErrorCode = "LIBRUS_SYNERGIA_NO_SESSION_ID"
    static let librusSynergiaAccessDenied: ErrorCode = "LIBRUS_SYNERGIA_ACCESS_DENIED"
    static let librusSynergiaMaintenance: ErrorCode = "LIBRUS_SYNERGIA_MAINTENANCE"
    static let librusSynergiaOther: ErrorCode = "LIBRUS_SYNERGIA_OTHER"
    // Wiadomości
    static let librusMessagesNoSessionId: ErrorCode = "LIBRUS_MESSAGES_NO_SESSION_ID"
    static let librusMessagesAccessDenied: ErrorCode = "LIBRUS_MESSAGES_ACCESS_DENIED"
    static let librusMessagesMaintenance: ErrorCode = "LIBRUS_MESSAGES_MAINTENANCE"
    static let librusMessagesError: ErrorCode = "LIBRUS_MESSAGES_ERROR"
    static let librusMessagesOther: ErrorCode = "LIBRUS_MESSAGES_OTHER"
    static let librusMessagesAttachmentNotFound: ErrorCode = "LIBRUS_MESSAGES_ATTACHMENT_NOT_FOUND"
    static let librusMessagesUnavailable: ErrorCode = "LIBRUS_MESSAGES_UNAVAILABLE"
}

enum LibrusErrors {
    /// Komunikat (po polsku) dla kodów specyficznych dla Librusa.
    static func message(_ code: ErrorCode) -> String? {
        switch code {
        case .librusPortalAccessDenied: return "Sesja konta LIBRUS Rodzina wygasła."
        case .librusPortalApiDisabled: return "Dostęp do API Librusa został wyłączony dla tego konta."
        case .librusPortalSynergiaDisconnected:
            return "Konto Synergia zostało odłączone od konta LIBRUS Rodzina. Zaloguj się na portal.librus.pl i połącz konto ponownie."
        case .librusPortalSynergiaNotFound: return "Nie znaleziono konta Synergia na koncie LIBRUS Rodzina."
        case .librusPortalNotActivated: return "Konto LIBRUS Rodzina nie zostało aktywowane."
        case .librusPortalActionError: return "Nie udało się zalogować do konta LIBRUS Rodzina."
        case .librusPortalCsrfMissing, .librusPortalCsrfExpired: return "Sesja logowania wygasła. Spróbuj ponownie."
        case .librusPortalSynergiaTokenMissing: return "Nie udało się pobrać tokenu konta Synergia."
        case .librusApiTokenExpired: return "Token dostępu do API Librusa wygasł."
        case .librusApiAccessDenied: return "Odmowa dostępu do API Librusa."
        case .librusApiRegAcceptNeeded: return "Należy zaakceptować regulamin na stronie Synergii."
        case .librusApiPasswordChangeRequired, .librusApiChangePasswordError: return "Należy zmienić hasło na stronie Synergii."
        case .librusApiConnectionProblems: return "Problem z połączeniem z serwerem Librusa."
        case .librusApiResourceAccessDenied: return "Brak dostępu do tych danych w Librusie."
        case .librusApiLuckyNumberNotActive: return "Szczęśliwy numerek nie jest aktywny w tej szkole."
        case .librusApiNotesNotActive: return "Uwagi nie są aktywne w tej szkole."
        case .librusSynergiaAccessDenied: return "Odmowa dostępu do strony Synergii."
        case .librusSynergiaMaintenance: return "Strona Synergii jest w trakcie prac technicznych."
        case .librusSynergiaTokenInvalid, .librusSynergiaNoToken, .librusSynergiaNoSessionId:
            return "Nie udało się zalogować do strony Synergii."
        case .librusMessagesAccessDenied: return "Odmowa dostępu do modułu wiadomości."
        case .librusMessagesMaintenance: return "Moduł wiadomości Librusa jest w trakcie prac technicznych."
        case .librusMessagesNoSessionId: return "Nie udało się zalogować do modułu wiadomości."
        case .librusMessagesAttachmentNotFound: return "Nie znaleziono załącznika."
        case .librusMessagesUnavailable: return "Moduł wiadomości jest niedostępny (wymaga weryfikacji CAPTCHA)."
        default: return nil
        }
    }

    static func error(_ code: ErrorCode, tag: String, response: String? = nil, message: String? = nil) -> ApiError {
        ApiError(code, message: message ?? LibrusErrors.message(code), response: response, tag: tag)
    }
}
