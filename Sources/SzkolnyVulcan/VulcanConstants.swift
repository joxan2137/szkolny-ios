//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Stałe modułu Vulcan UONET+ (API Hebe): identyfikatory endpointów, ścieżki API,
// kody błędów oraz mapowanie funkcji na endpointy.
// Na podstawie `VulcanFeatures.kt`, `data/api/Constants.kt` i `data/api/Errors.kt`.
//

import Foundation
import SzkolnyKit

// MARK: - Identyfikatory endpointów (kolejność wykonywania = rosnąco)

enum VulcanEndpoint {
    static let hebeMain = 3000
    static let hebePushConfig = 3005
    static let hebeAddressbook = 3010
    static let hebeTimetable = 3020
    static let hebeExams = 3030
    static let hebeGrades = 3040
    static let hebeGradeSummary = 3050
    static let hebeHomework = 3060
    static let hebeNotices = 3070
    static let hebeAttendance = 3080
    static let hebeTeachers = 3110
    static let hebeLuckyNumber = 3200
    static let hebeMessageBoxes = 3500
    /// Po skrzynkach wiadomości (3500).
    static let hebeAddressbook2 = 3501
    static let hebeMessagesInbox = 3510
    static let hebeMessagesSent = 3520

    /// Tekst postępu wyświetlany podczas synchronizacji endpointu.
    static func progressText(_ id: Int) -> String {
        switch id {
        case hebeMain: return "Pobieranie informacji o uczniu…"
        case hebePushConfig: return "Konfiguracja powiadomień…"
        case hebeAddressbook, hebeAddressbook2: return "Pobieranie książki adresowej…"
        case hebeTimetable: return "Pobieranie planu lekcji…"
        case hebeExams: return "Pobieranie sprawdzianów…"
        case hebeGrades: return "Pobieranie ocen…"
        case hebeGradeSummary: return "Pobieranie ocen proponowanych i końcowych…"
        case hebeHomework: return "Pobieranie zadań domowych…"
        case hebeNotices: return "Pobieranie uwag…"
        case hebeAttendance: return "Pobieranie frekwencji…"
        case hebeTeachers: return "Pobieranie listy nauczycieli…"
        case hebeLuckyNumber: return "Pobieranie szczęśliwego numerka…"
        case hebeMessageBoxes: return "Pobieranie skrzynek wiadomości…"
        case hebeMessagesInbox: return "Pobieranie wiadomości odebranych…"
        case hebeMessagesSent: return "Pobieranie wiadomości wysłanych…"
        default: return "Synchronizacja…"
        }
    }

    static func tag(_ id: Int) -> String {
        switch id {
        case hebeMain: return "VulcanHebeMain"
        case hebePushConfig: return "VulcanHebePushConfig"
        case hebeAddressbook: return "VulcanHebeAddressbook"
        case hebeAddressbook2: return "VulcanHebeAddressbook2"
        case hebeTimetable: return "VulcanHebeTimetable"
        case hebeExams: return "VulcanHebeExams"
        case hebeGrades: return "VulcanHebeGrades"
        case hebeGradeSummary: return "VulcanHebeGradeSummary"
        case hebeHomework: return "VulcanHebeHomework"
        case hebeNotices: return "VulcanHebeNotices"
        case hebeAttendance: return "VulcanHebeAttendance"
        case hebeTeachers: return "VulcanHebeTeachers"
        case hebeLuckyNumber: return "VulcanHebeLuckyNumber"
        case hebeMessageBoxes: return "VulcanHebeMessageBoxes"
        case hebeMessagesInbox, hebeMessagesSent: return "VulcanHebeMessages"
        default: return "Vulcan"
        }
    }
}

// MARK: - Ścieżki API Hebe

enum VulcanApi {
    static let userAgent = "Dart/2.10 (dart:io)"
    static let appName = "DzienniczekPlus 2.0"
    static let appVersion = "22.09.02 (G)"

    static let deviceNamePrefix = "Szkolny.eu "
    static let deviceNameSuffix = " - nie usuwać"

    static let registerNew = "api/mobile/register/new"
    static let main = "api/mobile/register/hebe"
    static let pushAll = "api/mobile/push/all"
    static let timetable = "api/mobile/schedule"
    static let timetableChanges = "api/mobile/schedule/changes"
    static let addressbook = "api/mobile/addressbook"
    static let teachers = "api/mobile/teacher"
    static let exams = "api/mobile/exam"
    static let grades = "api/mobile/grade"
    static let gradeSummary = "api/mobile/grade/summary"
    static let homework = "api/mobile/homework"
    static let notices = "api/mobile/note"
    static let attendance = "api/mobile/lesson"
    static let messageBox = "api/mobile/messagebox"
    static let messageBoxAddressbook = "api/mobile/messagebox/addressbook"
    static let messageBoxMessages = "api/mobile/messagebox/message"
    static let messageBoxStatus = "api/mobile/messagebox/message/status"
    static let messageBoxSend = "api/mobile/messagebox/message"
    static let luckyNumber = "api/mobile/school/lucky"

    /// Lista reguł routingu (prefiks tokenu → adres API) — używana, gdy prefiks tokenu nie jest znany.
    static let routingRulesUrl = "http://komponenty.vulcan.net.pl/UonetPlusMobile/RoutingRules.txt"

    /// Adres API na podstawie prefiksu tokenu (jak `DataVulcan.apiUrl` na Androidzie).
    static func baseUrl(forTokenPrefix prefix: String?) -> String? {
        switch prefix {
        case "3S1": return "https://lekcjaplus.vulcan.net.pl"
        case "TA1": return "https://uonetplus-komunikacja.umt.tarnow.pl"
        case "OP1": return "https://uonetplus-komunikacja.eszkola.opolskie.pl"
        case "RZ1": return "https://uonetplus-komunikacja.resman.pl"
        case "GD1": return "https://uonetplus-komunikacja.edu.gdansk.pl"
        case "KA1": return "https://uonetplus-komunikacja.mcuw.katowice.eu"
        case "KA2": return "https://uonetplus-komunikacja-test.mcuw.katowice.eu"
        case "LU1": return "https://uonetplus-komunikacja.edu.lublin.eu"
        case "LU2": return "https://test-uonetplus-komunikacja.edu.lublin.eu"
        case "P03": return "https://efeb-komunikacja-pro-efebmobile.pro.vulcan.pl"
        case "P01": return "http://efeb-komunikacja.pro-hudson.win.vulcan.pl"
        case "P02": return "http://efeb-komunikacja.pro-hudsonrc.win.vulcan.pl"
        case "P90": return "http://efeb-komunikacja-pro-mwujakowska.neo.win.vulcan.pl"
        case "KO1": return "https://uonetplus-komunikacja.eduportal.koszalin.pl"
        case "FK1", "FS1": return "http://api.fakelog.cf"
        case "SZ9": return "http://hack.szkolny.eu"
        default: return nil
        }
    }
}

/// Filtr list Hebe (`HebeFilterType`).
enum HebeFilterType: String {
    case byMessageBox = "byBox"
    case byPupil = "byPupil"
    case byPerson = "byPerson"
    case byPeriod = "byPeriod"
}

// MARK: - Mapowanie funkcji na endpointy (`VulcanFeatures`)

struct VulcanFeature {
    let type: FeatureType
    let endpoints: [Int]
    let shouldSync: ((VulcanSession) -> Bool)?

    init(_ type: FeatureType, _ endpoints: [Int], shouldSync: ((VulcanSession) -> Bool)? = nil) {
        self.type = type
        self.endpoints = endpoints
        self.shouldSync = shouldSync
    }

    /// Funkcje obsługiwane przez API Hebe. Szczęśliwy numerek z WWW (VULCAN_WEB_MAIN) nie jest przeniesiony —
    /// używany jest wyłącznie wariant Hebe (niższy priorytet na Androidzie, ale jedyny dostępny bez logowania CUFS).
    static let all: [VulcanFeature] = [
        VulcanFeature(.timetable, [VulcanEndpoint.hebeTimetable]),
        VulcanFeature(.agenda, [VulcanEndpoint.hebeExams]),
        VulcanFeature(.grades, [VulcanEndpoint.hebeGrades, VulcanEndpoint.hebeGradeSummary]),
        VulcanFeature(.homework, [VulcanEndpoint.hebeHomework]),
        VulcanFeature(.behaviour, [VulcanEndpoint.hebeNotices]),
        VulcanFeature(.attendance, [VulcanEndpoint.hebeAttendance]),
        VulcanFeature(.messagesInbox, [VulcanEndpoint.hebeMessagesInbox]),
        VulcanFeature(.messagesSent, [VulcanEndpoint.hebeMessagesSent]),
        VulcanFeature(.pushConfig, [VulcanEndpoint.hebePushConfig], shouldSync: { $0.shouldConfigurePush }),
        VulcanFeature(.luckyNumber, [VulcanEndpoint.hebeLuckyNumber], shouldSync: { $0.data.shouldSyncLuckyNumber() }),
        VulcanFeature(.alwaysNeeded, [
            VulcanEndpoint.hebeMain,
            VulcanEndpoint.hebeAddressbook,
            VulcanEndpoint.hebeTeachers,
            VulcanEndpoint.hebeMessageBoxes,
            VulcanEndpoint.hebeAddressbook2,
        ]),
    ]
}

// MARK: - Kody błędów

public extension ErrorCode {
    static let loginVulcanInvalidSymbol: ErrorCode = "LOGIN_VULCAN_INVALID_SYMBOL"
    static let loginVulcanInvalidToken: ErrorCode = "LOGIN_VULCAN_INVALID_TOKEN"
    static let loginVulcanInvalidPin0Remaining: ErrorCode = "LOGIN_VULCAN_INVALID_PIN_0_REMAINING"
    static let loginVulcanInvalidPin1Remaining: ErrorCode = "LOGIN_VULCAN_INVALID_PIN_1_REMAINING"
    static let loginVulcanInvalidPin2Remaining: ErrorCode = "LOGIN_VULCAN_INVALID_PIN_2_REMAINING"
    static let loginVulcanExpiredToken: ErrorCode = "LOGIN_VULCAN_EXPIRED_TOKEN"
    static let loginVulcanNoPupils: ErrorCode = "LOGIN_VULCAN_NO_PUPILS"
    static let vulcanAttachmentDownload: ErrorCode = "VULCAN_ATTACHMENT_DOWNLOAD"
    static let vulcanHebeOther: ErrorCode = "VULCAN_HEBE_OTHER"
    static let vulcanHebeSignatureError: ErrorCode = "VULCAN_HEBE_SIGNATURE_ERROR"
    static let vulcanHebeInvalidPayload: ErrorCode = "VULCAN_HEBE_INVALID_PAYLOAD"
    static let vulcanHebeFirebaseError: ErrorCode = "VULCAN_HEBE_FIREBASE_ERROR"
    static let vulcanHebeCertificateGone: ErrorCode = "VULCAN_HEBE_CERTIFICATE_GONE"
    static let vulcanHebeServerError: ErrorCode = "VULCAN_HEBE_SERVER_ERROR"
    static let vulcanHebeEntityNotFound: ErrorCode = "VULCAN_HEBE_ENTITY_NOT_FOUND"
    static let vulcanHebeMissingSenderEntry: ErrorCode = "VULCAN_HEBE_MISSING_SENDER_ENTRY"
}

extension ApiError {
    /// Komunikaty błędów Vulcana (z `values/errors.xml` aplikacji na Androida).
    static func vulcanMessage(_ code: ErrorCode) -> String? {
        switch code {
        case .loginVulcanInvalidSymbol: return "Nieprawidłowy symbol"
        case .loginVulcanInvalidToken: return "Nieprawidłowy token"
        case .loginVulcanInvalidPin0Remaining: return "Nieprawidłowy PIN. Wygeneruj nowy token."
        case .loginVulcanInvalidPin1Remaining: return "Nieprawidłowy PIN: pozostała 1 próba"
        case .loginVulcanInvalidPin2Remaining: return "Nieprawidłowy PIN: pozostały 2 próby"
        case .loginVulcanExpiredToken: return "Token wygasły, wygeneruj ponownie"
        case .loginVulcanNoPupils: return "Brak uczniów przypisanych do konta, bądź ukończyli oni już szkołę"
        case .vulcanAttachmentDownload: return "VULCAN®: nie znaleziono adresu załącznika"
        case .vulcanHebeOther: return "VULCAN®: nieznany błąd pobierania danych"
        case .vulcanHebeSignatureError: return "Nieprawidłowy podpis zapytania. Sprawdź ustawienia daty i godziny w systemie."
        case .vulcanHebeInvalidPayload: return "VULCAN®: zapytanie zawiera niepoprawne dane"
        case .vulcanHebeFirebaseError: return "Błąd powiadomień push. Sprawdź połączenie z internetem."
        case .vulcanHebeCertificateGone: return "VULCAN®: urządzenie usunięte. Zaloguj się ponownie do dziennika."
        case .vulcanHebeServerError: return "VULCAN®: błąd serwera. Dziennik może być przeciążony."
        case .vulcanHebeEntityNotFound: return "VULCAN®: nie znaleziono bytu"
        case .vulcanHebeMissingSenderEntry: return "Błąd wysyłania wiadomości - brak informacji o nadawcy."
        default: return nil
        }
    }

    /// Błąd Vulcana z polskim komunikatem.
    static func vulcan(_ code: ErrorCode, message: String? = nil, response: String? = nil, tag: String? = nil) -> ApiError {
        ApiError(code, message: message ?? vulcanMessage(code), response: response, tag: tag)
    }
}
