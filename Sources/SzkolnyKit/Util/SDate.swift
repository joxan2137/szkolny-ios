//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//

import Foundation

/// Strefa czasowa wszystkich dzienników (Polska).
public let schoolTimeZone: TimeZone = TimeZone(identifier: "Europe/Warsaw") ?? .current

/// Kalendarz gregoriański w polskiej strefie czasowej, poniedziałek jako pierwszy dzień tygodnia.
public let schoolCalendar: Calendar = {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = schoolTimeZone
    cal.firstWeekday = 2
    cal.locale = Locale(identifier: "pl_PL")
    return cal
}()

/// Data kalendarzowa (bez godziny) — odpowiednik klasy `Date` z aplikacji na Androida.
public struct SDate: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(_ year: Int, _ month: Int, _ day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(year: Int, month: Int, day: Int) {
        self.init(year, month, day)
    }

    /// Wartość liczbowa w formacie `YYYYMMDD`.
    public var value: Int { year * 10000 + month * 100 + day }

    public init(value: Int) {
        self.init(value / 10000, (value / 100) % 100, value % 100)
    }

    // MARK: Codable — zapisywane jako liczba YYYYMMDD

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(Int.self) {
            self.init(value: v)
        } else {
            let s = try c.decode(String.self)
            guard let d = SDate.fromYmd(s) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid date \(s)")
            }
            self = d
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(value)
    }

    public static func < (lhs: SDate, rhs: SDate) -> Bool { lhs.value < rhs.value }

    public var description: String { stringYmd }

    // MARK: Fabryki

    public static var today: SDate { SDate(date: Foundation.Date()) }

    public init(date: Foundation.Date) {
        let c = schoolCalendar.dateComponents([.year, .month, .day], from: date)
        self.init(c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    /// Z czasu uniksowego w milisekundach.
    public static func fromMillis(_ millis: Int64) -> SDate {
        SDate(date: Foundation.Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0))
    }

    /// Z czasu uniksowego w sekundach.
    public static func fromUnix(_ seconds: Int64) -> SDate {
        SDate(date: Foundation.Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    /// `2024-09-01` (także `2024-09-01 08:00:00`, `2024-09-01T08:00:00` — część czasu jest ignorowana).
    public static func fromYmd(_ string: String?) -> SDate? {
        guard let s = string?.trimmingCharacters(in: .whitespaces), s.count >= 8 else { return nil }
        let parts = s.prefix(10).split(whereSeparator: { $0 == "-" || $0 == "." || $0 == "/" })
        guard parts.count >= 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2].prefix(2)) else { return nil }
        return SDate(y, m, d)
    }

    /// `01.09.2024` lub `1-9-2024`.
    public static func fromDmy(_ string: String?) -> SDate? {
        guard let s = string?.trimmingCharacters(in: .whitespaces) else { return nil }
        let parts = s.split(whereSeparator: { $0 == "-" || $0 == "." || $0 == "/" || $0 == " " })
        guard parts.count >= 3,
              let d = Int(parts[0]), let m = Int(parts[1]), let y = Int(parts[2].prefix(4)) else { return nil }
        return SDate(y, m, d)
    }

    /// `20240901`
    public static func fromValue(_ string: String?) -> SDate? {
        guard let s = string, s.count == 8, let v = Int(s) else { return nil }
        return SDate(value: v)
    }

    /// Data ISO8601 (np. `2024-09-01T08:00:00+02:00`) → czas w milisekundach.
    public static func isoToMillis(_ string: String?) -> Int64? {
        guard let s = string, !s.isEmpty else { return nil }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: s) { return Int64(d.timeIntervalSince1970 * 1000) }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        if let d = f2.date(from: s) { return Int64(d.timeIntervalSince1970 * 1000) }
        // `2024-09-01 08:00:00` lub `2024-09-01T08:00:00` bez strefy — czas polski
        let normalized = s.replacingOccurrences(of: "T", with: " ")
        let parts = normalized.split(separator: " ")
        if let date = SDate.fromYmd(String(parts.first ?? "")) {
            let time = parts.count > 1 ? STime.fromHms(String(parts[1])) : STime(0, 0, 0)
            return date.combine(with: time ?? STime(0, 0, 0))
        }
        return nil
    }

    // MARK: Właściwości

    /// Dzień tygodnia: 0 = poniedziałek … 6 = niedziela.
    public var weekDay: Int {
        let wd = schoolCalendar.component(.weekday, from: foundationDate) // 1 = niedziela
        return (wd + 5) % 7
    }

    /// `Foundation.Date` o północy tego dnia (czas polski).
    public var foundationDate: Foundation.Date {
        schoolCalendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Foundation.Date(timeIntervalSince1970: 0)
    }

    /// Czas uniksowy w milisekundach (północ).
    public var millis: Int64 { Int64(foundationDate.timeIntervalSince1970 * 1000) }

    /// Połączenie daty i godziny w czas uniksowy (ms).
    public func combine(with time: STime?) -> Int64 {
        guard let time else { return millis }
        let d = schoolCalendar.date(from: DateComponents(year: year, month: month, day: day,
                                                         hour: time.hour, minute: time.minute, second: time.second))
        return Int64((d ?? foundationDate).timeIntervalSince1970 * 1000)
    }

    public var stringYmd: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var stringDmy: String { String(format: "%02d.%02d.%04d", day, month, year) }
    public var stringDm: String { String(format: "%02d.%02d", day, month) }
    public var stringValue: String { String(format: "%04d%02d%02d", year, month, day) }

    // MARK: Operacje

    public func adding(days: Int = 0, months: Int = 0, years: Int = 0) -> SDate {
        var comps = DateComponents()
        comps.day = days
        comps.month = months
        comps.year = years
        let d = schoolCalendar.date(byAdding: comps, to: foundationDate) ?? foundationDate
        return SDate(date: d)
    }

    /// Poniedziałek tygodnia, w którym znajduje się ta data.
    public var weekStart: SDate { adding(days: -weekDay) }
    /// Niedziela tygodnia, w którym znajduje się ta data.
    public var weekEnd: SDate { weekStart.adding(days: 6) }

    public func days(until other: SDate) -> Int {
        schoolCalendar.dateComponents([.day], from: foundationDate, to: other.foundationDate).day ?? 0
    }

    public var isWeekend: Bool { weekDay >= 5 }

    /// Pełna nazwa dnia tygodnia po polsku.
    public var weekDayName: String { SDate.weekDayNames[weekDay] }
    public static let weekDayNames = ["poniedziałek", "wtorek", "środa", "czwartek", "piątek", "sobota", "niedziela"]
    public static let weekDayShortNames = ["pn", "wt", "śr", "cz", "pt", "sb", "nd"]
    public static let monthNames = ["stycznia", "lutego", "marca", "kwietnia", "maja", "czerwca", "lipca",
                                    "sierpnia", "września", "października", "listopada", "grudnia"]
    public static let monthNamesNominative = ["styczeń", "luty", "marzec", "kwiecień", "maj", "czerwiec", "lipiec",
                                              "sierpień", "wrzesień", "październik", "listopad", "grudzień"]

    /// np. `1 września`
    public var formattedShort: String { "\(day) \(SDate.monthNames[max(0, min(11, month - 1))])" }
    /// np. `1 września 2024`
    public var formattedLong: String { "\(formattedShort) \(year)" }

    /// Czytelny opis względny: „dzisiaj”, „jutro”, „wczoraj”, „poniedziałek, 1 września”.
    public var formattedRelative: String {
        let diff = SDate.today.days(until: self)
        switch diff {
        case 0: return "dzisiaj"
        case 1: return "jutro"
        case 2: return "pojutrze"
        case -1: return "wczoraj"
        case -2: return "przedwczoraj"
        default: return "\(weekDayName), \(formattedShort)"
        }
    }

    /// Rok szkolny, w którym jest ta data (rok rozpoczęcia).
    public var schoolYearStart: Int { month < 8 ? year - 1 : year }
}
