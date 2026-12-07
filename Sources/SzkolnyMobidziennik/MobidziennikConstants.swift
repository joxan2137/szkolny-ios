//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Mobidziennik — stałe: identyfikatory endpointów, kody błędów, wyrażenia regularne
// (odpowiedniki `MobidziennikFeatures.kt`, części `Errors.kt` i `Regexes.kt`).
//

import Foundation
import SzkolnyKit

/// Identyfikatory endpointów (jak `ENDPOINT_MOBIDZIENNIK_*`). Kolejność synchronizacji = rosnące ID.
enum MobidziennikEndpoint {
    static let apiMain = 1000
    static let webMessagesInbox = 2011
    static let webMessagesSent = 2012
    static let webMessagesAll = 2019
    static let webCalendar = 2020
    static let webGrades = 2030
    static let webNotices = 2040
    static let webAttendance = 2050
    static let webManuals = 2100
    static let webAccountEmail = 2200
    /// Nieużywany jako endpoint (tylko pobieranie zadania domowego).
    static let webHomework = 2300
    static let webTimetable = 2400
    static let api2Main = 3000

    static func progressText(_ id: Int) -> String {
        switch id {
        case apiMain: return "Pobieranie danych…"
        case webMessagesInbox: return "Pobieranie wiadomości odebranych…"
        case webMessagesSent: return "Pobieranie wiadomości wysłanych…"
        case webMessagesAll: return "Pobieranie wiadomości…"
        case webCalendar: return "Pobieranie kalendarza klasowego…"
        case webGrades: return "Pobieranie ocen…"
        case webAttendance: return "Pobieranie frekwencji…"
        case webAccountEmail: return "Pobieranie danych konta…"
        case webTimetable: return "Pobieranie planu lekcji…"
        case api2Main: return "Konfiguracja powiadomień…"
        default: return "Synchronizacja…"
        }
    }

    static func tag(_ id: Int) -> String {
        switch id {
        case apiMain: return "MobidziennikApi"
        case webMessagesInbox: return "MobidziennikWebMessagesInbox"
        case webMessagesSent: return "MobidziennikWebMessagesSent"
        case webMessagesAll: return "MobidziennikWebMessagesAll"
        case webCalendar: return "MobidziennikWebCalendar"
        case webGrades: return "MobidziennikWebGrades"
        case webAttendance: return "MobidziennikWebAttendance"
        case webAccountEmail: return "MobidziennikWebAccountEmail"
        case webTimetable: return "MobidziennikWebTimetable"
        case api2Main: return "MobidziennikApi2Main"
        default: return "Mobidziennik"
        }
    }
}

enum MobidziennikConst {
    /// Klucz aplikacji przekazywany przy logowaniu (`Mobidziennik.API_KEY`).
    static let apiKey = "szkolny_eu_72c7dbc8b97f1e5dd2d118cacf51c2b8543d15c0f65b7a59979adb0a1296b235d7febb826dd2a28688def6efe0811b924b04d7f3c7b7d005354e06dc56815d57"
    /// Na Androidzie: systemowy `http.agent` (Dalvik).
    static let userAgent = "Dalvik/2.1.0 (Linux; U; Android 13)"
    static let tableSeparator = "T@B#LA"
    static let day: Int64 = 24 * 60 * 60
    /// Czas ważności sesji WWW (s).
    static let sessionLifetime: Int64 = 45 * 60
}

// MARK: - Kody błędów

public extension ErrorCode {
    static let mobidziennikWebOldPassword: ErrorCode = "LOGIN_MOBIDZIENNIK_WEB_OLD_PASSWORD"
    static let mobidziennikWebInvalidDevice: ErrorCode = "LOGIN_MOBIDZIENNIK_WEB_INVALID_DEVICE"
    static let mobidziennikWebArchived: ErrorCode = "LOGIN_MOBIDZIENNIK_WEB_ARCHIVED"
    static let mobidziennikWebInvalidAddress: ErrorCode = "LOGIN_MOBIDZIENNIK_WEB_INVALID_ADDRESS"
    static let mobidziennikWebLoginOther: ErrorCode = "LOGIN_MOBIDZIENNIK_WEB_OTHER"
    static let mobidziennikWebNoSessionId: ErrorCode = "LOGIN_MOBIDZIENNIK_WEB_NO_SESSION_ID"
    static let mobidziennikWebAccessDenied: ErrorCode = "MOBIDZIENNIK_WEB_ACCESS_DENIED"
    static let mobidziennikWebInvalidResponse: ErrorCode = "MOBIDZIENNIK_WEB_INVALID_RESPONSE"
    static let mobidziennikWebServerProblem: ErrorCode = "MOBIDZIENNIK_WEB_SERVER_PROBLEM"
    static let mobidziennikApi2InvalidLogin: ErrorCode = "LOGIN_MOBIDZIENNIK_API2_INVALID_LOGIN"
    static let mobidziennikApi2Other: ErrorCode = "LOGIN_MOBIDZIENNIK_API2_OTHER"
}

enum MobidziennikErrors {
    /// Błędy, po których nie ma sensu kontynuować synchronizacji kolejnych endpointów.
    static let fatal: Set<ErrorCode> = [
        .cancelled, .noInternet, .timeout, .maintenance, .loginDataMissing, .loginInvalidCredentials,
        .mobidziennikWebOldPassword, .mobidziennikWebInvalidDevice, .mobidziennikWebArchived,
        .mobidziennikWebInvalidAddress, .mobidziennikWebLoginOther, .mobidziennikWebNoSessionId,
        .mobidziennikWebAccessDenied, .mobidziennikWebServerProblem,
    ]

    static func isFatal(_ error: Error) -> Bool {
        guard let e = error as? ApiError else { return false }
        return fatal.contains(e.code)
    }

    /// Błąd logowania na podstawie odpowiedzi `/api/` (inna niż `ok`).
    static func loginError(_ text: String, response: HTTPResponse?, tag: String) -> ApiError {
        let raw = response?.text ?? text
        if text == "Nie jestes zalogowany" {
            return ApiError(.loginInvalidCredentials, message: "Nieprawidłowy login lub hasło.", response: raw, tag: tag)
        }
        if text == "ifun" {
            return ApiError(.mobidziennikWebInvalidDevice, message: "MobiDziennik: nieprawidłowe urządzenie.", response: raw, tag: tag)
        }
        if text == "stare haslo" {
            return ApiError(.mobidziennikWebOldPassword, message: "Podano stare hasło. Użyj aktualnego hasła do MobiDziennika.", response: raw, tag: tag)
        }
        if text == "Archiwum" {
            return ApiError(.mobidziennikWebArchived, message: "Wybrany dziennik jest archiwalny — logowanie nie jest możliwe.", response: raw, tag: tag)
        }
        if text == "Trwają prace techniczne lub pojawił się jakiś problem" || text.contains("przerwa techniczna") {
            return ApiError(.maintenance, message: "Chwilowa przerwa techniczna MobiDziennika lub inny problem z serwerem.", response: raw, tag: tag)
        }
        if text.contains("Uuuups... nieprawidłowy adres") {
            return ApiError(.mobidziennikWebInvalidAddress, message: "Nieprawidłowy adres (nazwa serwera) szkoły.", response: raw, tag: tag)
        }
        if let response, !response.isSuccess {
            return ApiError.fromHTTP(response, tag: tag)
        }
        return ApiError(.mobidziennikWebLoginOther, message: "Nieznany błąd logowania do MobiDziennika.", response: raw, tag: tag)
    }
}

// MARK: - Wyrażenia regularne (z `Regexes.kt`; `DOT_MATCHES_ALL` → `(?s)`, `MULTILINE` → `(?m)`)

enum MobiRegex {
    static let notDigits = #"[^0-9]"#
    static let htmlBr = #"<br\s?/?>"#

    static let gradesSubjectName = #"(?s)<div.*?>\n*\s*(.+?)\s*\n*(?:<.*?)??</div>"#
    static let gradesColor = #"(?s)background-color:([#A-Fa-f0-9]+);"#
    static let gradesCategory = #"(?s)>&nbsp;(.+?):</span>"#
    static let gradesClassAverage = #"(?s)Średnia ocen:.*<strong>([0-9]*\.?[0-9]*)</strong>"#
    static let gradesAddedDate = #"(?s)Wpisano:.*<strong>.+?,\s([0-9]+)\s(.+?)\s([0-9]{4}),\sgodzina\s([0-9:]+)</strong>"#
    static let gradesCountToAvg = #"(?s)Liczona do średniej:.*?<strong>nie<br\s*/?></strong>"#
    static let gradesDetails = #"(?s)<strong.*?>(.+?)</strong>.*?<sup>.+?</sup>.*?(?:<small>\((.+?)\)</small>.*?)?<span>.*?Wartość oceny:.*?<strong>([0-9.]+)</strong>.*?Wpisał\(a\):.*?<strong>(.+?)</strong>.*?(?:Komentarz:.*?<strong>(.+?)</strong>)?</span>"#

    static let eventType = #"(?s)\(([0-9A-ząęóżźńśłć]*?)\)$"#
    static let luckyNumber = #"(?s)class="szczesliwy_numerek".*?>0?([0-9]+)/?0?([0-9]+)?</a>"#
    static let classCalendar = #"(?m)events: (.+),$"#

    static let webAttachment = #"href="https://.+?\.mobidziennik.pl/.+?&(?:amp;)?zalacznik(_rozwiazania)?=([0-9]+)".+?>(.+?)(?: <small.+?\(([0-9.]+)\s(M|K|G|)B\)</small>)?</a>"#

    static let messageReadDate = #"(?s)czas przeczytania:.+?,\s([0-9]+)\s(.+?)\s([0-9]{4}),\sgodzina\s([0-9:]+)"#
    static let messageSentReadDate = #"(?s).+?,\s([0-9]+)\s(.+?)\s([0-9]{4}),\sgodzina\s([0-9:]+)"#
    static let messageSentReadBy = #"([0-9]+)/([0-9]+)"#
    static let messageRecipientsJson = #"(?m)odbiorcy: (\[.+?\]),$"#

    static let accountEmail = #"(?s)name="email" value="(.+?@.+?\..+?)""#

    static let attendanceTypes = #"(?s)Legenda:.+?normal;">(.+?)</span>"#
    static let attendanceTable = #"(?s)<table .+?id="obecnosci_tabela">(.+?)</table>"#
    static let attendanceLessonCount = #"rel="([0-9-]{10})" colspan="([0-9]+)""#
    static let attendanceEntries = #"(?s)font-size:.+?class=".*?">(.*?)</td>"#
    static let attendanceColumns = #"(?s)<tr><td class="border-right1".+?/td>(.+?)</tr>"#
    static let attendanceColumn = #"(?s)(<td.+?>)(.*?)</td>"#
    static let attendanceColumnSpan = #"colspan="(\d+)""#
    static let attendanceRange = #"(?s)<span>([0-9:]+) - .+? (.+?)</span></a>"#
    static let attendanceLesson = #"(?s)<strong>(.+?)</strong>\s*<small>\s*\((.+?),\s*(.+?)\)"#

    static let webHomeworkAddedDate = #"Wpisał\(a\):</td>\s+<th>\s+(.+?), (.+?), ([0-9]{1,2}) (.+?) ([0-9]{4}), godzina ([0-9:]+)"#

    static let timetableTop = #"(?s)<div class="plansc_top">.+?</div></div>"#
    static let timetableCell = #"(?s)<div class="plansc_cnt_w" style="(.+?)">.+?style="(.+?)".+?title="(.+?)".+?>\s+(.+?)\s+</div>"#
    static let timetableLeft = #"(?s)<div class="plansc_godz">.+?</div></div>"#

    static let eventContent = #"(?s)<h1>(.+?) <small>\(wpisał\(a\) (.+?) w dniu ([0-9-]{10})\).+?<strong>(.+?)</strong><br"#

    /// Wszystkie wzorce (do testu kompilacji).
    static let all: [String] = [
        notDigits, htmlBr, gradesSubjectName, gradesColor, gradesCategory, gradesClassAverage, gradesAddedDate,
        gradesCountToAvg, gradesDetails, eventType, luckyNumber, classCalendar, webAttachment, messageReadDate,
        messageSentReadDate, messageSentReadBy, messageRecipientsJson, accountEmail, attendanceTypes, attendanceTable,
        attendanceLessonCount, attendanceEntries, attendanceColumns, attendanceColumn, attendanceColumnSpan,
        attendanceRange, attendanceLesson, webHomeworkAddedDate, timetableTop, timetableCell, timetableLeft, eventContent,
    ]
}
