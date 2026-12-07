//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiednik `DataLibrus`: akcesory danych logowania (tokeny, sesje) zapisywanych w `loginStore`
// i `profile.studentData`, stan zalogowania oraz mechanizm ponawiania po błędach sesji
// (`Librus.wrapCallback` z Androida).
//

import Foundation
import SzkolnyKit

/// Metody logowania Librusa (`LoginMethod.LIBRUS_*`).
enum LibrusLoginMethod: Int, Comparable, CaseIterable, Sendable {
    case portal = 2100
    case api = 2200
    case synergia = 2300
    case messages = 2400

    static func < (lhs: LibrusLoginMethod, rhs: LibrusLoginMethod) -> Bool { lhs.rawValue < rhs.rawValue }
}

final class LibrusContext {
    let data: SyncData
    /// Metody logowania, które są aktualnie spełnione (ważne tokeny / sesje).
    var loginMethods: Set<LibrusLoginMethod> = []
    /// `false`, gdy moduł wiadomości wymaga CAPTCHA — wtedy wiadomości są pobierane ze strony Synergii.
    var messagesLoginSuccessful = true
    /// Kody błędów obsłużonych już w tej operacji (ten sam błąd drugi raz = błąd krytyczny).
    var internalErrors: Set<ErrorCode> = []
    /// Nieudane logowania (aby nie powtarzać ich dla każdego endpointu).
    var failedLogins: [LibrusLoginMethod: ApiError] = [:]
    /// Dane ucznia w trakcie pierwszego logowania (gdy nie ma jeszcze profilu).
    private var pendingStudentData: JSONDict = [:]

    init(_ data: SyncData) {
        self.data = data
        satisfyLoginMethods()
    }

    var mode: LoginMode { data.loginStore.mode }
    var profileId: Int { data.profileId }
    var profile: Profile? { data.profile }
    var nowUnix: Int64 { currentTimeMillis() / 1000 }

    /// `profile.studentData` (lub tymczasowy słownik podczas pierwszego logowania).
    var studentData: JSONDict {
        get { data.profile?.studentData ?? pendingStudentData }
        set {
            if data.profile != nil {
                data.profile?.studentData = newValue
            } else {
                pendingStudentData = newValue
            }
        }
    }

    // MARK: - Stan logowania

    func isPortalLoginValid() -> Bool {
        portalTokenExpiryTime - 30 > nowUnix && !(portalRefreshToken ?? "").isEmpty && !(portalAccessToken ?? "").isEmpty
    }

    func isApiLoginValid() -> Bool {
        apiTokenExpiryTime - 30 > nowUnix && !(apiAccessToken ?? "").isEmpty
    }

    func isSynergiaLoginValid() -> Bool {
        synergiaSessionIdExpiryTime - 30 > nowUnix && !(synergiaSessionId ?? "").isEmpty
    }

    func isMessagesLoginValid() -> Bool {
        messagesSessionIdExpiryTime - 30 > nowUnix && !(messagesSessionId ?? "").isEmpty
    }

    func satisfyLoginMethods() {
        loginMethods.removeAll()
        if isPortalLoginValid() { loginMethods.insert(.portal) }
        if isApiLoginValid() { loginMethods.insert(.api) }
        if isSynergiaLoginValid(), let sid = synergiaSessionId {
            loginMethods.insert(.synergia)
            data.http.cookies.set(name: "DZIENNIKSID", value: sid, domain: LibrusConst.synergiaHost)
        }
        if isMessagesLoginValid(), let sid = messagesSessionId {
            loginMethods.insert(.messages)
            data.http.cookies.set(name: "DZIENNIKSID", value: sid, domain: LibrusConst.messagesHost)
        }
    }

    /// Czy metoda logowania jest możliwa w tym trybie (`LoginMethod.isPossible`).
    func isPossible(_ method: LibrusLoginMethod) -> Bool {
        switch method {
        case .portal: return mode == .librusEmail
        case .api, .synergia, .messages: return true
        }
    }

    /// Metoda logowania wymagana przed daną (`LoginMethod.requiredLoginMethod`).
    func requiredMethod(_ method: LibrusLoginMethod) -> LibrusLoginMethod? {
        switch method {
        case .portal: return nil
        case .api: return mode == .librusEmail ? .portal : nil
        case .synergia: return .api
        case .messages: return .synergia
        }
    }

    /// Wszystkie metody logowania potrzebne do spełnienia danej (posortowane).
    func loginChain(_ method: LibrusLoginMethod) -> [LibrusLoginMethod] {
        var result: [LibrusLoginMethod] = []
        var m: LibrusLoginMethod? = method
        while let current = m {
            result.append(current)
            m = requiredMethod(current)
        }
        return Array(Set(result)).sorted()
    }

    /// Generuje kod użytkownika (`DataLibrus.generateUserCode`).
    var userCode: String { "\(schoolName ?? "null"):\(apiLogin ?? "null")" }

    // MARK: - Portal

    var portalEmail: String? {
        get { data.loginStore.getLoginData("email") }
        set { data.loginStore.putLoginData("email", newValue) }
    }
    var portalPassword: String? {
        get { data.loginStore.getLoginData("password") }
        set { data.loginStore.putLoginData("password", newValue) }
    }
    var portalAccessToken: String? {
        get { data.loginStore.getLoginData("accessToken") }
        set { data.loginStore.putLoginData("accessToken", newValue) }
    }
    var portalRefreshToken: String? {
        get { data.loginStore.getLoginData("refreshToken") }
        set { data.loginStore.putLoginData("refreshToken", newValue) }
    }
    /// Czas wygaśnięcia tokenu Portalu (UNIX, sekundy).
    var portalTokenExpiryTime: Int64 {
        get { data.loginStore.data.getLong("tokenExpiryTime") ?? 0 }
        set { data.loginStore.putLoginData("tokenExpiryTime", newValue) }
    }

    // MARK: - API

    /// Login Synergii (np. `1234567u`) — w danych ucznia; w trybie Synergia także w danych logowania.
    var apiLogin: String? {
        get { studentData.getString("accountLogin") ?? data.loginStore.getLoginData("accountLogin") }
        set { studentData.put("accountLogin", newValue) }
    }
    /// Hasło Synergii — przechowywane tylko w danych logowania (pęk kluczy), nie w profilu.
    var apiPassword: String? {
        get { data.loginStore.getLoginData("accountPassword") ?? studentData.getString("accountPassword") }
        set { data.loginStore.putLoginData("accountPassword", newValue) }
    }
    /// Kod JST (tylko pierwsze logowanie w trybie JST).
    var apiCode: String? { data.loginStore.getLoginData("accountCode") ?? studentData.getString("accountCode") }
    /// PIN JST (tylko pierwsze logowanie w trybie JST).
    var apiPin: String? { data.loginStore.getLoginData("accountPin") ?? studentData.getString("accountPin") }

    var apiAccessToken: String? {
        get { studentData.getString("accountToken") }
        set { if let newValue { studentData.put("accountToken", newValue) } }
    }
    var apiRefreshToken: String? {
        get { studentData.getString("accountRefreshToken") }
        set { if let newValue { studentData.put("accountRefreshToken", newValue) } }
    }
    func clearApiRefreshToken() { studentData.removeValue(forKey: "accountRefreshToken") }
    /// Czas wygaśnięcia tokenu API (UNIX, sekundy).
    var apiTokenExpiryTime: Int64 {
        get { studentData.getLong("accountTokenTime") ?? 0 }
        set { studentData.put("accountTokenTime", newValue) }
    }

    // MARK: - Synergia / Wiadomości

    var synergiaSessionId: String? {
        get { studentData.getString("accountSID") }
        set { studentData.put("accountSID", newValue) }
    }
    var synergiaSessionIdExpiryTime: Int64 {
        get { studentData.getLong("accountSIDTime") ?? 0 }
        set { studentData.put("accountSIDTime", newValue) }
    }
    var messagesSessionId: String? {
        get { studentData.getString("messagesSID") }
        set { studentData.put("messagesSID", newValue) }
    }
    var messagesSessionIdExpiryTime: Int64 {
        get { studentData.getLong("messagesSIDTime") ?? 0 }
        set { studentData.put("messagesSIDTime", newValue) }
    }

    // MARK: - Inne

    var isPremium: Bool {
        get { studentData.getBoolean("isPremium") ?? false }
        set { studentData.put("isPremium", newValue) }
    }
    var schoolName: String? {
        get { studentData.getString("schoolName") }
        set { studentData.put("schoolName", newValue) }
    }
    var unitId: Int64 {
        get { studentData.getLong("unitId") ?? 0 }
        set { studentData.put("unitId", newValue) }
    }
    var startPointsSemester1: Int {
        get { studentData.getInt("startPointsSemester1") ?? 0 }
        set { studentData.put("startPointsSemester1", newValue) }
    }
    var startPointsSemester2: Int {
        get { studentData.getInt("startPointsSemester2") ?? 0 }
        set { studentData.put("startPointsSemester2", newValue) }
    }
    var enablePointGrades: Bool {
        get { studentData.getBoolean("enablePointGrades") ?? true }
        set { studentData.put("enablePointGrades", newValue) }
    }
    var enableDescriptiveGrades: Bool {
        get { studentData.getBoolean("enableDescriptiveGrades") ?? true }
        set { studentData.put("enableDescriptiveGrades", newValue) }
    }
    var timetableNotPublic: Bool {
        get { studentData.getBoolean("timetableNotPublic") ?? false }
        set { studentData.put("timetableNotPublic", newValue) }
    }

    // MARK: - Lekcje Librusa (pamięć podręczna `LibrusLesson`)

    struct LibrusLesson: Equatable {
        var lessonId: Int64
        var teacherId: Int64
        var subjectId: Int64
        var teamId: Int64?
    }

    func librusLesson(_ id: Int64) -> LibrusLesson? {
        guard let obj = data.cache["librusLessons"]?[String(id)], obj.isObject else { return nil }
        return LibrusLesson(lessonId: id, teacherId: obj.getLong("teacherId") ?? -1, subjectId: obj.getLong("subjectId") ?? -1,
                            teamId: obj.getLong("teamId"))
    }

    func putLibrusLessons(_ lessons: [LibrusLesson]) {
        var map = data.cache["librusLessons"]?.objectValue ?? [:]
        for l in lessons {
            var o: [String: JSON] = ["teacherId": .int(l.teacherId), "subjectId": .int(l.subjectId)]
            if let t = l.teamId { o["teamId"] = .int(t) }
            map[String(l.lessonId)] = .object(o)
        }
        data.cache["librusLessons"] = .object(map)
    }

    // MARK: - Metadane

    /// Odpowiednik `setSeenMetadataList` z Androida: nowy element jest dodawany z podanymi flagami,
    /// a istniejącemu aktualizowana jest tylko flaga „przeczytane”.
    func setSeenMetadata(_ type: MetadataType, _ id: Int64, seen: Bool, notified: Bool) {
        let m = Metadata(profileId: profileId, thingType: type, thingId: id, seen: seen, notified: notified)
        data.metadata.append(m)
        data.setSeenMetadata.append(m)
    }

    // MARK: - Ponawianie po błędach sesji

    /// Wykonuje operację; po błędzie wygasłej sesji unieważnia odpowiednie logowanie i ponawia
    /// (każdy kod błędu jest obsługiwany najwyżej raz — jak `Librus.wrapCallback`).
    func withRetry<T>(_ body: () async throws -> T) async throws -> T {
        while true {
            do {
                return try await body()
            } catch let error as ApiError {
                guard handleInternalError(error) else { throw error }
            }
        }
    }

    /// Zwraca `true`, jeśli operację należy ponowić.
    func handleInternalError(_ error: ApiError) -> Bool {
        if internalErrors.contains(error.code) { return false }
        switch error.code {
        case .librusPortalAccessDenied:
            loginMethods.remove(.portal)
            failedLogins.removeAll()
            portalTokenExpiryTime = 0
        case .librusApiAccessDenied, .librusApiTokenExpired:
            loginMethods.remove(.api)
            failedLogins.removeAll()
            apiTokenExpiryTime = 0
        case .librusSynergiaAccessDenied:
            loginMethods.remove(.synergia)
            failedLogins.removeAll()
            synergiaSessionIdExpiryTime = 0
        case .librusMessagesAccessDenied:
            loginMethods.remove(.messages)
            failedLogins.removeAll()
            messagesSessionIdExpiryTime = 0
        case .librusPortalNoCode, .librusPortalCsrfMissing, .librusPortalCsrfExpired, .librusPortalCodeRevoked,
             .librusPortalCodeExpired:
            failedLogins.removeValue(forKey: .portal)
        case .librusPortalNoRefresh, .librusPortalRefreshRevoked, .librusPortalRefreshInvalid:
            failedLogins.removeValue(forKey: .portal)
            portalRefreshToken = nil
        case .librusSynergiaTokenInvalid, .librusSynergiaNoToken, .librusSynergiaNoSessionId:
            failedLogins.removeValue(forKey: .synergia)
        case .librusMessagesNoSessionId:
            failedLogins.removeValue(forKey: .messages)
        default:
            return false
        }
        internalErrors.insert(error.code)
        return true
    }
}

// MARK: - Pomocnicze

extension JSON {
    /// Elementy tablicy będące obiektami (`asJsonObjectList()`).
    func librusObjects(_ key: String) -> [JSON] {
        (getJsonArray(key) ?? []).filter { $0.isObject }
    }
}

enum LibrusUtil {
    /// Czas z nagłówka `Date` odpowiedzi (UNIX, sekundy) — `Response.getUnixDate()`.
    static func unixDate(_ response: HTTPResponse?) -> Int64 {
        guard let s = response?.header("date") else { return currentTimeMillis() / 1000 }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        for format in ["EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, dd MMM yyyy HH:mm:ss Z"] {
            f.dateFormat = format
            if let d = f.date(from: s) { return Int64(d.timeIntervalSince1970) }
        }
        return currentTimeMillis() / 1000
    }

    /// `Date.fromIso` z Androida — przy błędzie bieżący czas.
    static func isoMillis(_ s: String?) -> Int64 {
        SDate.isoToMillis(s?.trimmingCharacters(in: .whitespaces)) ?? currentTimeMillis()
    }

    /// `Utils.crc16` z Androida (zawsze dodatnie, 32768…98303).
    static func crc16(_ string: String) -> Int64 {
        var crc = 0xFFFF
        for b in Array(string.utf8) {
            crc = ((crc >> 8) | (crc << 8)) & 0xFFFF
            crc ^= Int(b)
            crc ^= (crc & 0xFF) >> 4
            crc ^= (crc << 12) & 0xFFFF
            crc ^= ((crc & 0xFF) << 5) & 0xFFFF
        }
        crc &= 0xFFFF
        return Int64(crc + 32768)
    }

    /// `buildFullName(first, last)`
    static func fullName(_ first: String?, _ last: String?) -> String {
        "\(first ?? "") \(last ?? "")".fixName()
    }

    /// „Jan Kowalski” → „Jan K.”
    static func shortName(_ name: String) -> String {
        let parts = name.components(separatedBy: " ")
        if parts.count > 1, let c = parts[1].first { return "\(parts[0]) \(c)." }
        return parts[0]
    }

    /// „Kowalski Jan” ↔ „Jan Kowalski”
    static func swapFirstLast(_ name: String) -> String {
        let parts = name.components(separatedBy: " ")
        return parts.count > 1 ? "\(parts[1]) \(parts[0])" : parts[0]
    }

    /// `String.splitName()` — (pierwszy, drugi) wyraz.
    static func splitName(_ name: String) -> (String, String)? {
        let parts = name.components(separatedBy: " ")
        return parts.count >= 2 ? (parts[0], parts[1]) : nil
    }

    /// Pierwsze litery wyrazów (małe) — `String.firstLettersName`.
    static func firstLetters(_ name: String) -> String {
        name.components(separatedBy: " ").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .compactMap { $0.first.map { String($0).lowercased() } }.joined()
    }

    /// `contains` jak w Kotlinie (pusty tekst zawsze zawarty).
    static func contains(_ s: String, _ sub: String) -> Bool {
        sub.isEmpty || s.range(of: sub) != nil
    }

    /// Formatowanie liczby jak `DecimalFormat("#.##")` (polski separator dziesiętny).
    static func formatNumber(_ v: Float) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "pl_PL")
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        f.usesGroupingSeparator = false
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }

    static func base64(_ s: String) -> String { Data(s.utf8).base64EncodedString() }

    /// Rozwiązuje (względny) adres z nagłówka `Location`.
    static func resolve(_ location: String, relativeTo base: URL) -> String {
        if location.hasPrefix(LibrusConst.redirectURL) { return location }
        return URL(string: location, relativeTo: base)?.absoluteString ?? location
    }

    /// Krótka nazwa typu obecności (`AttendanceManager.getTypeShort`).
    static func attendanceTypeShort(_ baseType: Int) -> String {
        switch baseType {
        case Attendance.typePresent: return "ob"
        case Attendance.typePresentCustom: return "   "
        case Attendance.typeAbsent: return "nb"
        case Attendance.typeAbsentExcused: return "u"
        case Attendance.typeReleased: return "zw"
        case Attendance.typeBelated: return "sp"
        case Attendance.typeBelatedExcused: return "su"
        case Attendance.typeDayFree: return "w"
        default: return "?"
        }
    }
}
