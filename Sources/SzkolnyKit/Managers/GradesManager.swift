//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Logika ocen: wartości, kolory i średnie (na podstawie `GradesManager` z Androida).
//

import Foundation

/// Średnie z przedmiotu.
public struct SubjectAverages: Sendable, Hashable {
    public var semester1Average: Float?
    public var semester2Average: Float?
    public var yearAverage: Float?
    public var semester1Proposed: Grade?
    public var semester1Final: Grade?
    public var semester2Proposed: Grade?
    public var semester2Final: Grade?
    public var yearProposed: Grade?
    public var yearFinal: Grade?
    /// Suma punktów (dla ocen punktowych).
    public var semester1PointSum: Float?
    public var semester2PointSum: Float?
}

public struct GradesManager: Sendable {
    public var config: GradesConfig
    public var schoolType: SchoolType

    public init(config: GradesConfig, schoolType: SchoolType = .standard) {
        self.config = config
        self.schoolType = schoolType
    }

    public init(profile: Profile) {
        self.init(config: profile.config.grades, schoolType: profile.schoolType)
    }

    // MARK: Wartości

    /// Wartość liczbowa oceny po nazwie („4+” → 4.5).
    public static func value(of name: String) -> Float {
        switch name.lowercased().trimmingCharacters(in: .whitespaces) {
        case "1-": return 0.75
        case "1": return 1.00
        case "1+": return 1.50
        case "2-": return 1.75
        case "2": return 2.00
        case "2+": return 2.50
        case "3-": return 2.75
        case "3": return 3.00
        case "3+": return 3.50
        case "4-": return 3.75
        case "4": return 4.00
        case "4+": return 4.50
        case "5-": return 4.75
        case "5": return 5.00
        case "5+": return 5.50
        case "6-": return 5.75
        case "6": return 6.00
        case "6+": return 6.50
        case "niedostateczny", "f": return 1
        case "dopuszczający", "e": return 2
        case "dostateczny", "d": return 3
        case "dobry", "c": return 4
        case "bardzo dobry", "b": return 5
        case "celujący", "a": return 6
        default: return 0
        }
    }

    /// Zamienia słowną nazwę oceny na cyfrową („bardzo dobry plus” → „5+”).
    public static func numberName(of name: String) -> String {
        switch name.lowercased() {
        case "niedostateczny", "f": return "1"
        case "niedostateczny plus", "f+": return "1+"
        case "niedostateczny minus", "f-": return "1-"
        case "dopuszczający", "e": return "2"
        case "dopuszczający plus", "e+": return "2+"
        case "dopuszczający minus", "e-": return "2-"
        case "dostateczny", "d": return "3"
        case "dostateczny plus", "d+": return "3+"
        case "dostateczny minus", "d-": return "3-"
        case "dobry", "c": return "4"
        case "dobry plus", "c+": return "4+"
        case "dobry minus", "c-": return "4-"
        case "bardzo dobry", "b": return "5"
        case "bardzo dobry plus", "b+": return "5+"
        case "bardzo dobry minus", "b-": return "5-"
        case "celujący", "a": return "6"
        case "celujący plus", "a+": return "6+"
        case "celujący minus", "a-": return "6-"
        default: return name
        }
    }

    /// Zaokrąglona ocena (część ułamkowa ≥ 0,75 zaokrąglana w górę).
    public static func roundedGrade(_ value: Float) -> Int {
        Int(value.rounded(.down)) + (value.truncatingRemainder(dividingBy: 1) >= 0.75 ? 1 : 0)
    }

    /// Wartość oceny z uwzględnieniem ustawionych wartości plusa i minusa.
    public func gradeValue(_ grade: Grade) -> Float {
        guard config.plusValue != nil || config.minusValue != nil else { return grade.value }
        guard let m = grade.name.firstMatch("^([+-])?([0-6])([+-])?$"), var value = Float(m[2]) else { return grade.value }
        let sign = m[1].isEmpty ? m[3] : m[1]
        switch sign {
        case "+":
            guard let plus = config.plusValue else { return grade.value }
            value += plus
        case "-":
            guard let minus = config.minusValue else { return grade.value }
            value -= minus
        default:
            return grade.value
        }
        return value
    }

    /// Waga oceny w średniej (0, jeśli nie jest liczona).
    public func gradeWeight(_ grade: Grade) -> Float {
        if config.dontCountEnabled,
           config.dontCountGrades.contains(grade.name.lowercased().trimmingCharacters(in: .whitespaces)) {
            return 0
        }
        return grade.weight
    }

    // MARK: Kolory

    /// Kolor oceny (ARGB).
    public func gradeColor(_ grade: Grade) -> Int {
        let defColor = config.colorMode == GradesConfig.colorModeDefault
        let valueMax = grade.valueMax ?? 0
        let rgb: Int
        switch grade.type {
        case Grade.typePointSum where !defColor:
            if grade.id < 0 { rgb = grade.color & 0xffffff }
            else if grade.value < 0 { rgb = 0xf44336 }
            else if grade.value > 0 { rgb = 0x4caf50 }
            else { rgb = 0xbdbdbd }
        case Grade.typePointAvg where !defColor:
            if valueMax == 0 {
                rgb = 0xbdbdbd
            } else {
                let pct = grade.value / valueMax * 100
                switch pct {
                case ..<30: rgb = 0xf50000
                case ..<50: rgb = 0xff5722
                case ..<75: rgb = 0xff9100
                case ..<90: rgb = 0xffd600
                case ..<98: rgb = 0x00c853
                default: rgb = 0x0091ea
                }
            }
        case Grade.typeNormal where defColor:
            rgb = grade.color & 0xffffff
        case Grade.typeNormal where schoolType == .university:
            switch grade.name.lowercased() {
            case "zal": rgb = 0x4caf50
            case "nb", "nk": rgb = 0xff7043
            case "2.0", "nzal": rgb = 0xff3d00
            case "3.0": rgb = 0xffff00
            case "3.5": rgb = 0xc6ff00
            case "4.0": rgb = 0x76ff03
            case "4.5": rgb = 0x64dd17
            case "5.0": rgb = 0x00c853
            default: rgb = grade.color & 0xffffff
            }
        case Grade.typeNormal...Grade.typeYearFinal:
            rgb = GradesManager.colorForName(grade.name) ?? (grade.color & 0xffffff)
        default:
            rgb = grade.color & 0xffffff
        }
        return Int(Int32(bitPattern: UInt32(0xff000000) | UInt32(rgb & 0xffffff)))
    }

    public static func colorForName(_ name: String) -> Int? {
        switch name.lowercased() {
        case "+", "++", "+++": return 0x4caf50
        case "0", "-", "-,", "-,-,", "np", "np.", "npnp", "np,", "np,np,", "bs", "nk", "bz": return 0xff7043
        case "1-", "1", "f", "ng": return 0xff0000
        case "1+", "ef": return 0xff3d00
        case "2-", "2", "e", "ndp": return 0xff9100
        case "2+", "de": return 0xffab00
        case "3-", "3", "d", "popr": return 0xffff00
        case "3+", "cd": return 0xc6ff00
        case "4-", "4", "c", "db": return 0x76ff03
        case "4+", "bc": return 0x64dd17
        case "5-", "5", "b", "bdb": return 0x00c853
        case "5+", "ab": return 0x00bfa5
        case "6-", "6", "a", "wz": return 0x2196f3
        case "6+", "a+": return 0x0091ea
        default: return nil
        }
    }

    /// Opis wagi („waga 3”, „nie liczona do średniej” …).
    public func weightText(_ grade: Grade) -> String? {
        switch grade.type {
        case Grade.typeNormal:
            if grade.weight == 0 { return "nie liczona do średniej" }
            var s = "waga \(GradesManager.format(grade.weight))"
            if config.showClassAverage, let avg = grade.classAverage, avg != 0 {
                s += ", średnia klasy \(GradesManager.format(avg))"
            }
            return s
        case Grade.typePointAvg: return "max. \(GradesManager.format(grade.valueMax ?? 0)) pkt"
        case Grade.typeNoGrade: return "brak oceny"
        default: return nil
        }
    }

    public static func format(_ v: Float, maxFractionDigits: Int = 2) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "pl_PL")
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = maxFractionDigits
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }

    // MARK: Średnie

    /// Średnia ważona (lub arytmetyczna, gdy wszystkie wagi = 0 i włączona opcja) z listy ocen zwykłych.
    public func average(of grades: [Grade]) -> Float? {
        var sum: Float = 0
        var weights: Float = 0
        var simpleSum: Float = 0
        var simpleCount: Float = 0
        for g in grades where g.type == Grade.typeNormal {
            if config.hideImproved && g.isImproved { continue }
            let v = gradeValue(g)
            guard v > 0 else { continue }
            let w = gradeWeight(g)
            sum += v * w
            weights += w
            if !(config.dontCountEnabled && config.dontCountGrades.contains(g.name.lowercased())) {
                simpleSum += v
                simpleCount += 1
            }
        }
        if weights > 0 { return sum / weights }
        if config.averageWithoutWeight && simpleCount > 0 { return simpleSum / simpleCount }
        return nil
    }

    /// Średnia punktowa (suma zdobytych / suma maksymalnych × 100%).
    public func pointAverage(of grades: [Grade]) -> Float? {
        let pts = grades.filter { $0.type == Grade.typePointAvg }
        let max = pts.reduce(Float(0)) { $0 + ($1.valueMax ?? 0) }
        guard max > 0 else { return nil }
        return pts.reduce(Float(0)) { $0 + $1.value } / max * 100
    }

    /// Średnie z przedmiotu dla obu semestrów i roku.
    public func averages(for grades: [Grade]) -> SubjectAverages {
        var r = SubjectAverages()
        let s1 = grades.filter { $0.semester == 1 }
        let s2 = grades.filter { $0.semester == 2 }
        r.semester1Average = average(of: s1)
        r.semester2Average = average(of: s2)
        r.semester1Proposed = grades.last { $0.type == Grade.typeSemester1Proposed }
        r.semester1Final = grades.last { $0.type == Grade.typeSemester1Final }
        r.semester2Proposed = grades.last { $0.type == Grade.typeSemester2Proposed }
        r.semester2Final = grades.last { $0.type == Grade.typeSemester2Final }
        r.yearProposed = grades.last { $0.type == Grade.typeYearProposed }
        r.yearFinal = grades.last { $0.type == Grade.typeYearFinal }
        let sum1 = s1.filter { $0.type == Grade.typePointSum }
        let sum2 = s2.filter { $0.type == Grade.typePointSum }
        if !sum1.isEmpty { r.semester1PointSum = sum1.reduce(0) { $0 + $1.value } }
        if !sum2.isEmpty { r.semester2PointSum = sum2.reduce(0) { $0 + $1.value } }

        let sem1Value = r.semester1Final.map { $0.value } ?? r.semester1Average
        let sem2Value = r.semester2Final.map { $0.value } ?? r.semester2Average
        switch config.yearAverageMode {
        case GradesConfig.yearAvg1Avg2Avg:
            r.yearAverage = avg2(r.semester1Average, r.semester2Average)
        case GradesConfig.yearAvg1Sem2Avg:
            r.yearAverage = avg2(sem1Value, r.semester2Average)
        case GradesConfig.yearAvg1Avg2Sem:
            r.yearAverage = avg2(r.semester1Average, sem2Value)
        case GradesConfig.yearAvg1Sem2Sem:
            r.yearAverage = avg2(sem1Value, sem2Value)
        default:
            r.yearAverage = average(of: grades)
        }
        return r
    }

    private func avg2(_ a: Float?, _ b: Float?) -> Float? {
        switch (a, b) {
        case let (a?, b?): return (a + b) / 2
        case let (a?, nil): return a
        case let (nil, b?): return b
        default: return nil
        }
    }

    /// Średnia ze średnich przedmiotów (do podsumowania).
    public func overallAverage(subjectAverages: [Float?]) -> Float? {
        let vals = subjectAverages.compactMap { $0 }.filter { $0 > 0 }
        guard !vals.isEmpty else { return nil }
        return vals.reduce(0, +) / Float(vals.count)
    }

    /// Średnia z ocen końcowych (przewidywana średnia na świadectwie).
    public func finalGradesAverage(_ finals: [Grade]) -> Float? {
        let vals = finals.map { $0.value }.filter { $0 > 0 }
        guard !vals.isEmpty else { return nil }
        return vals.reduce(0, +) / Float(vals.count)
    }
}

/// Statystyki frekwencji.
public struct AttendanceStats: Sendable {
    public var counts: [Int: Int] = [:]
    public var total: Int = 0
    public var presencePercent: Float?

    public init(_ list: [Attendance]) {
        for a in list where a.isCounted {
            counts[a.baseType, default: 0] += 1
            total += 1
        }
        let present = (counts[Attendance.typePresent] ?? 0) + (counts[Attendance.typePresentCustom] ?? 0)
            + (counts[Attendance.typeBelated] ?? 0) + (counts[Attendance.typeBelatedExcused] ?? 0)
            + (counts[Attendance.typeReleased] ?? 0)
        let absent = (counts[Attendance.typeAbsent] ?? 0) + (counts[Attendance.typeAbsentExcused] ?? 0)
        if present + absent > 0 {
            presencePercent = Float(present) / Float(present + absent) * 100
        }
    }

    public static func typeName(_ baseType: Int) -> String {
        switch baseType {
        case Attendance.typePresent: return "obecność"
        case Attendance.typePresentCustom: return "obecność (inna)"
        case Attendance.typeAbsent: return "nieobecność"
        case Attendance.typeAbsentExcused: return "nieobecność usprawiedliwiona"
        case Attendance.typeReleased: return "zwolnienie"
        case Attendance.typeBelated: return "spóźnienie"
        case Attendance.typeBelatedExcused: return "spóźnienie usprawiedliwione"
        case Attendance.typeDayFree: return "dzień wolny"
        default: return "inne"
        }
    }

    /// Domyślny kolor typu frekwencji (ARGB).
    public static func defaultColor(_ baseType: Int) -> Int {
        let rgb: UInt32
        switch baseType {
        case Attendance.typePresent: rgb = 0x009688
        case Attendance.typeAbsent: rgb = 0xff3d00
        case Attendance.typeAbsentExcused: rgb = 0x76ff03
        case Attendance.typeReleased: rgb = 0x9e9e9e
        case Attendance.typeBelated, Attendance.typeBelatedExcused: rgb = 0xffc107
        case Attendance.typeDayFree: rgb = 0x43a047
        default: rgb = 0x3f51b5
        }
        return Colors.argb(rgb)
    }
}
