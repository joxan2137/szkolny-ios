//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation

/// Godzina (bez daty) — odpowiednik klasy `Time` z aplikacji na Androida.
public struct STime: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public var hour: Int
    public var minute: Int
    public var second: Int

    public init(_ hour: Int, _ minute: Int, _ second: Int = 0) {
        self.hour = hour
        self.minute = minute
        self.second = second
    }

    /// Wartość liczbowa w formacie `HHMMSS`.
    public var value: Int { hour * 10000 + minute * 100 + second }

    public init(value: Int) {
        self.init(value / 10000, (value / 100) % 100, value % 100)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(Int.self) {
            self.init(value: v)
        } else {
            let s = try c.decode(String.self)
            guard let t = STime.fromHms(s) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid time \(s)")
            }
            self = t
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(value)
    }

    public static func < (lhs: STime, rhs: STime) -> Bool { lhs.value < rhs.value }

    public var description: String { stringHm }

    public static var now: STime { STime(date: Foundation.Date()) }

    public init(date: Foundation.Date) {
        let c = schoolCalendar.dateComponents([.hour, .minute, .second], from: date)
        self.init(c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    public static func fromMillis(_ millis: Int64) -> STime {
        STime(date: Foundation.Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0))
    }

    /// `08:00`, `8:00`, `08:00:00`, `08.00`
    public static func fromHms(_ string: String?) -> STime? {
        guard let s = string?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        let parts = s.split(whereSeparator: { $0 == ":" || $0 == "." })
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1].prefix(2)) else { return nil }
        let sec = parts.count > 2 ? Int(parts[2].prefix(2)) ?? 0 : 0
        return STime(h, m, sec)
    }

    /// Alias zgodny z nazewnictwem Androida.
    public static func fromHm(_ string: String?) -> STime? { fromHms(string) }

    /// `0800` lub `080000`
    public static func fromValue(_ string: String?) -> STime? {
        guard let s = string, let v = Int(s) else { return nil }
        if s.count <= 4 { return STime(v / 100, v % 100) }
        return STime(value: v)
    }

    public var stringHm: String { String(format: "%d:%02d", hour, minute) }
    public var stringHHmm: String { String(format: "%02d:%02d", hour, minute) }
    public var stringHms: String { String(format: "%02d:%02d:%02d", hour, minute, second) }

    /// Liczba sekund od północy.
    public var secondsOfDay: Int { hour * 3600 + minute * 60 + second }

    public init(secondsOfDay: Int) {
        let s = max(0, secondsOfDay)
        self.init((s / 3600) % 24, (s / 60) % 60, s % 60)
    }

    public func adding(minutes: Int) -> STime { STime(secondsOfDay: secondsOfDay + minutes * 60) }

    /// Różnica w sekundach (`other - self`).
    public func seconds(until other: STime) -> Int { other.secondsOfDay - secondsOfDay }
}
