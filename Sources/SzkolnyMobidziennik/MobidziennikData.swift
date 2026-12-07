//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Mobidziennik — kontekst operacji (odpowiednik `DataMobidziennik`): dostęp do danych logowania,
// danych ucznia i stanu pośredniego, współdzielonego między endpointami jednej synchronizacji.
//

import Foundation
import SzkolnyKit

final class MobidziennikData {
    let data: SyncData

    /// Zespół klasy ucznia (z tabeli powiązań zrzutu bazy) — `data.teamClass` na Androidzie.
    var classTeamId: Int64?

    /// Postęp bieżącego endpointu (początek i szerokość przedziału) — dla endpointów z wieloma żądaniami.
    var progressBase: Double = 0
    var progressSpan: Double = 0

    init(_ data: SyncData) {
        self.data = data
    }

    var profileId: Int { data.profileId }
    var profileEmpty: Bool { data.profile?.empty ?? false }

    // MARK: - Dane logowania (`loginStore`)

    /// Nazwa serwera (subdomena) — np. `szkola` dla `szkola.mobidziennik.pl`.
    var serverName: String? {
        data.loginStore.getLoginData("serverName").map(MobidziennikData.normalizeServerName)?.notEmptyOrNil
    }

    var username: String? {
        data.loginStore.getLoginData("username")?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().notEmptyOrNil
    }

    var password: String? { data.loginStore.getLoginData("password")?.notEmptyOrNil }

    var host: String { "\(serverName ?? "").mobidziennik.pl" }
    var baseUrl: String { "https://\(host)" }

    /// Akceptuje też pełny adres strony (`https://szkola.mobidziennik.pl/dziennik`).
    static func normalizeServerName(_ s: String) -> String {
        var v = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where v.hasPrefix(prefix) {
            v = String(v.dropFirst(prefix.count))
        }
        v = v.substringBefore("/")
        if v.hasSuffix(".mobidziennik.pl") {
            v = String(v.dropLast(".mobidziennik.pl".count))
        }
        return v
    }

    // MARK: Sesja WWW

    var webSessionKey: String? {
        get { data.loginStore.getLoginData("sessionCookie")?.notEmptyOrNil }
        set { data.loginStore.putLoginData("sessionCookie", newValue) }
    }

    var webSessionValue: String? {
        get { data.loginStore.getLoginData("sessionID")?.notEmptyOrNil }
        set { data.loginStore.putLoginData("sessionID", newValue) }
    }

    var webServerId: String? {
        get { data.loginStore.getLoginData("sessionServer")?.notEmptyOrNil }
        set { data.loginStore.putLoginData("sessionServer", newValue) }
    }

    /// Czas wygaśnięcia sesji (s, czas uniksowy).
    var webSessionExpiry: Int64 {
        get { data.loginStore.getLoginData("sessionIDTime", default: Int64(0)) }
        set { data.loginStore.putLoginData("sessionIDTime", newValue) }
    }

    /// Identyfikator urządzenia (na Androidzie `ANDROID_ID`) — generowany raz i zapamiętywany.
    var deviceId: String {
        if let id = data.loginStore.getLoginData("deviceId")?.notEmptyOrNil { return id }
        let id = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))
        data.loginStore.putLoginData("deviceId", id)
        return id
    }

    // MARK: - Dane ucznia (`profile.studentData`)

    var studentId: Int {
        get { data.profile?.getStudentData("studentId", default: 0) ?? 0 }
        set { data.profile?.putStudentData("studentId", newValue) }
    }

    /// Globalny identyfikator (API 2 i powiadomienia push).
    var globalId: String? {
        get { data.profile?.getStudentData("globalId")?.notEmptyOrNil }
        set { data.profile?.putStudentData("globalId", newValue) }
    }

    /// E-mail konta (z `/dziennik/edytujprofil`) — potrzebny do logowania do API 2.
    var loginEmail: String? {
        get { data.profile?.getStudentData("email")?.notEmptyOrNil }
        set { data.profile?.putStudentData("email", newValue) }
    }

    /// Login w API 2 (np. `7063@2019@zslpoznan`).
    var loginId: String? {
        get { data.profile?.getStudentData("loginId")?.notEmptyOrNil }
        set { data.profile?.putStudentData("loginId", newValue) }
    }

    var authCookie: String? {
        get { data.profile?.getStudentData("ciasteczkoAutoryzacji")?.notEmptyOrNil }
        set { data.profile?.putStudentData("ciasteczkoAutoryzacji", newValue) }
    }

    /// `generateUserCode()` z Androida.
    var userCode: String { "\(serverName ?? ""):\(username ?? ""):\(studentId)" }

    // MARK: - Wyszukiwanie

    /// Nauczyciel o nazwie „Nazwisko Imię” (porównanie po normalizacji, jak `fullNameLastFirst`).
    func teacherId(lastFirst name: String) -> Int64? {
        let n = name.fixName()
        guard !n.isEmpty else { return nil }
        return data.teachers.values.singleOrNil { $0.fullNameLastFirst == n }?.id
    }

    func subjectId(longName name: String) -> Int64? {
        data.subjects.values.singleOrNil { $0.longName == name }?.id
    }

    /// ID zespołu klasy ucznia.
    var teamClassId: Int64? {
        if let classTeamId { return classTeamId }
        if let name = data.profile?.studentClassName,
           let t = data.teams.values.singleOrNil(where: { $0.type == Team.typeClass && $0.name == name }) {
            return t.id
        }
        return data.teamClass?.id
    }
}

// MARK: - Parsowanie dat, czasu i innych drobiazgów

enum MobiParse {
    static let monthsGenitive = ["stycznia", "lutego", "marca", "kwietnia", "maja", "czerwca", "lipca", "sierpnia",
                                 "września", "października", "listopada", "grudnia"]
    static let monthsShort = ["sty", "lut", "mar", "kwi", "maj", "cze", "lip", "sie", "wrz", "paź", "lis", "gru"]

    /// `2024-09-01` lub `20240901…` (pierwsze 8 cyfr) → data.
    static func date(_ string: String?) -> SDate? {
        guard let s = string?.trimmingCharacters(in: .whitespacesAndNewlines), s.count >= 8 else { return nil }
        if s.contains("-") { return SDate.fromYmd(s) }
        guard let v = Int(s.prefix(8)) else { return nil }
        let d = SDate(value: v)
        guard (1...12).contains(d.month), (1...31).contains(d.day) else { return nil }
        return d
    }

    /// `Time.fromYmdHm`: `YYYYMMDDHHMM…` → godzina (00:00 przy błędzie).
    static func time(_ string: String?) -> STime {
        guard let s = string?.trimmingCharacters(in: .whitespacesAndNewlines), s.count >= 12 else { return STime(0, 0) }
        let chars = Array(s)
        guard let h = Int(String(chars[8..<10])), let m = Int(String(chars[10..<12])) else { return STime(0, 0) }
        return STime(h, m)
    }

    /// `yyyyMMddHHmmss` → czas (ms).
    static func dateTimeMillis(_ string: String?) -> Int64? {
        guard let s = string?.trimmingCharacters(in: .whitespacesAndNewlines), s.count >= 14,
              let date = date(s) else { return nil }
        let chars = Array(s)
        guard let h = Int(String(chars[8..<10])), let m = Int(String(chars[10..<12])),
              let sec = Int(String(chars[12..<14])) else { return nil }
        return date.combine(with: STime(h, m, sec))
    }

    /// `Date.fromIsoHm`: `2024-09-01 08:00` → czas (ms); przy błędzie — teraz.
    static func isoHmMillis(_ string: String?) -> Int64 {
        guard let s = string?.trimmingCharacters(in: .whitespacesAndNewlines), s.count >= 16,
              let date = SDate.fromYmd(s) else { return currentTimeMillis() }
        let chars = Array(s)
        guard let h = Int(String(chars[11..<13])), let m = Int(String(chars[14..<16])) else { return currentTimeMillis() }
        return date.combine(with: STime(h, m))
    }

    /// „stycznia” → 1 (domyślnie 1).
    static func monthFromName(_ name: String) -> Int {
        (monthsGenitive.firstIndex(of: name.lowercased()) ?? 0) + 1
    }

    static func monthFromNameOrNil(_ name: String) -> Int? {
        monthsGenitive.firstIndex(of: name.lowercased()).map { $0 + 1 }
    }

    /// `DataMobidziennik.parseDateTime`: „pt, 4 lut, 09:11” → data (bieżący rok) i godzina.
    static func parseDateTime(_ string: String, today: SDate = .today) -> (SDate, STime) {
        let parts = string.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
        // „dzisiaj, 09:11” / „09:11”
        if parts.count < 4 {
            let time = parts.last.flatMap { STime.fromHm($0) } ?? STime(0, 0)
            return (today, time)
        }
        let day = Int(parts[1]) ?? 1
        let month = (monthsShort.firstIndex(of: parts[2].lowercased()) ?? 0) + 1
        let time = STime.fromHm(parts[3]) ?? STime(0, 0)
        return (SDate(today.year, month, day), time)
    }

    /// `Utils.crc16` z Androida (identyfikatory wydarzeń bez ID).
    static func crc16(_ string: String) -> Int {
        var crc = 0xFFFF
        for b in Array(string.utf8) {
            crc = ((crc >> 8) | (crc << 8)) & 0xffff
            crc ^= Int(b)
            crc ^= (crc & 0xff) >> 4
            crc ^= (crc << 12) & 0xffff
            crc ^= ((crc & 0xff) << 5) & 0xffff
        }
        crc &= 0xffff
        return crc + 32768
    }

    /// `String.hashCode()` z Javy — deterministyczny, zgodny z Androidem (ID frekwencji).
    static func javaHashCode(_ string: String) -> Int32 {
        var h: Int32 = 0
        for unit in string.utf16 {
            h = 31 &* h &+ Int32(unit)
        }
        return h
    }

    /// Kotlinowe `split("|")` (zachowuje puste elementy).
    static func columns(_ row: String) -> [String] {
        row.components(separatedBy: "|")
    }

    /// `"12.5%"` → 12.5
    static func percent(_ s: String?) -> Float? {
        guard let s else { return nil }
        var v = s.trimmingCharacters(in: .whitespaces)
        while v.hasSuffix("%") { v.removeLast() }
        return Float(v)
    }

    /// Prosty parser deklaracji CSS (`a: b; c: d`).
    static func css(_ css: String) -> [String: String] {
        var result: [String: String] = [:]
        for item in css.split(separator: ";", omittingEmptySubsequences: false) {
            let spl = item.split(separator: ":", omittingEmptySubsequences: false)
            guard spl.count == 2 else { continue }
            result[spl[0].trimmingCharacters(in: .whitespaces)] = spl[1].trimmingCharacters(in: .whitespaces)
        }
        return result
    }
}

extension Array where Element == String {
    /// Kolumna wiersza (pusty tekst, gdy jej brak).
    func col(_ i: Int) -> String { i >= 0 && i < count ? self[i] : "" }
}

extension String {
    /// Kotlinowe `substringAfter(delimiter, missingDelimiterValue = "")`.
    func substringAfterOrEmpty(_ delimiter: String) -> String {
        guard let r = range(of: delimiter) else { return "" }
        return String(self[r.upperBound...])
    }

    /// Kotlinowe `trim(char)` — usuwa znak z obu końców.
    func trimmingChar(_ c: Character) -> String {
        var s = Substring(self)
        while s.first == c { s.removeFirst() }
        while s.last == c { s.removeLast() }
        return String(s)
    }
}
