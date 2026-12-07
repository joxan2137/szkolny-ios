//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation

/// Ustawienia ocen dla profilu.
public struct GradesConfig: Codable, Hashable, Sendable {
    public static let yearAvg1Avg2Avg = 0
    public static let yearAvg1Sem2Avg = 1
    public static let yearAvg1Avg2Sem = 2
    public static let yearAvg1Sem2Sem = 3
    public static let yearAllGrades = 4

    public static let colorModeDefault = 0
    public static let colorModeWeighted = 1

    public var yearAverageMode: Int = GradesConfig.yearAllGrades
    public var colorMode: Int = GradesConfig.colorModeWeighted
    /// Wartość plusa (np. 0.5) — `nil` oznacza wartość z e-dziennika.
    public var plusValue: Float?
    /// Wartość minusa (np. 0.25) — `nil` oznacza wartość z e-dziennika.
    public var minusValue: Float?
    public var dontCountEnabled: Bool = false
    public var dontCountGrades: [String] = ["nb", "0", "bz", "np"]
    public var hideImproved: Bool = false
    public var averageWithoutWeight: Bool = true
    public var showClassAverage: Bool = true

    public init() {}
}

/// Ustawienia profilu.
public struct ProfileConfig: Codable, Hashable, Sendable {
    public var grades = GradesConfig()
    /// Wyłączone typy powiadomień.
    public var disabledNotifications: [MetadataType] = []
    /// Liczba dni wstecz, z których pokazywać zadania domowe.
    public var homeworkPastDays: Int = 7
    /// Pokaż zakończone ogłoszenia.
    public var showEndedAnnouncements: Bool = false
    public init() {}
}

/// Profil ucznia (jedno konto może mieć wiele profili, np. rodzic z kilkorgiem dzieci).
public struct Profile: Codable, Hashable, Identifiable, Sendable {
    public static let registrationUnspecified = 0
    public static let registrationDisabled = 1
    public static let registrationEnabled = 2

    public var id: Int
    public var loginStoreId: Int
    public var loginStoreType: LoginType
    public var name: String
    public var subname: String?
    /// Imię i nazwisko ucznia (niezależnie od typu konta).
    public var studentNameLong: String
    public var studentNameShort: String
    /// Imię i nazwisko właściciela konta, jeśli jest to konto rodzica (`nil` = konto ucznia).
    public var accountName: String?
    /// Dane specyficzne dla e-dziennika (np. identyfikatory ucznia).
    public var studentData: JSONDict

    public var image: String?
    /// `true` do czasu pierwszej pełnej synchronizacji (nowe dane nie generują wtedy powiadomień).
    public var empty: Bool = true
    public var archived: Bool = false
    public var syncEnabled: Bool = true
    public var registration: Int = Profile.registrationUnspecified
    public var userCode: String = ""
    public var archiveId: Int?

    /// Numer w dzienniku.
    public var studentNumber: Int = -1
    public var studentClassName: String?
    public var studentSchoolYearStart: Int
    public var dateSemester1Start: SDate
    public var dateSemester2Start: SDate
    public var dateYearEnd: SDate
    public var lastReceiversSync: Int64 = 0
    /// Ostatnia pełna synchronizacja (ms).
    public var lastFullSync: Int64 = 0

    public var config = ProfileConfig()

    public init(id: Int, loginStoreId: Int, loginStoreType: LoginType, name: String = "", subname: String? = nil,
                studentNameLong: String = "", studentNameShort: String = "", accountName: String? = nil,
                studentData: JSONDict = [:]) {
        self.id = id
        self.loginStoreId = loginStoreId
        self.loginStoreType = loginStoreType
        self.name = name
        self.subname = subname
        self.studentNameLong = studentNameLong
        self.studentNameShort = studentNameShort
        self.accountName = accountName
        self.studentData = studentData
        let yearStart = SDate.today.schoolYearStart
        self.studentSchoolYearStart = yearStart
        self.dateSemester1Start = SDate(yearStart, 9, 1)
        self.dateSemester2Start = SDate(yearStart + 1, 2, 1)
        self.dateYearEnd = SDate(yearStart + 1, 6, 30)
    }

    public init(from decoder: Decoder) throws {
        // Tolerancyjne dekodowanie — nowe pola mają wartości domyślne.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        loginStoreId = try c.decode(Int.self, forKey: .loginStoreId)
        loginStoreType = try c.decode(LoginType.self, forKey: .loginStoreType)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        subname = try c.decodeIfPresent(String.self, forKey: .subname)
        studentNameLong = try c.decodeIfPresent(String.self, forKey: .studentNameLong) ?? ""
        studentNameShort = try c.decodeIfPresent(String.self, forKey: .studentNameShort) ?? ""
        accountName = try c.decodeIfPresent(String.self, forKey: .accountName)
        studentData = try c.decodeIfPresent(JSONDict.self, forKey: .studentData) ?? [:]
        image = try c.decodeIfPresent(String.self, forKey: .image)
        empty = try c.decodeIfPresent(Bool.self, forKey: .empty) ?? true
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        syncEnabled = try c.decodeIfPresent(Bool.self, forKey: .syncEnabled) ?? true
        registration = try c.decodeIfPresent(Int.self, forKey: .registration) ?? 0
        userCode = try c.decodeIfPresent(String.self, forKey: .userCode) ?? ""
        archiveId = try c.decodeIfPresent(Int.self, forKey: .archiveId)
        studentNumber = try c.decodeIfPresent(Int.self, forKey: .studentNumber) ?? -1
        studentClassName = try c.decodeIfPresent(String.self, forKey: .studentClassName)
        let yearStart = SDate.today.schoolYearStart
        studentSchoolYearStart = try c.decodeIfPresent(Int.self, forKey: .studentSchoolYearStart) ?? yearStart
        dateSemester1Start = try c.decodeIfPresent(SDate.self, forKey: .dateSemester1Start) ?? SDate(yearStart, 9, 1)
        dateSemester2Start = try c.decodeIfPresent(SDate.self, forKey: .dateSemester2Start) ?? SDate(yearStart + 1, 2, 1)
        dateYearEnd = try c.decodeIfPresent(SDate.self, forKey: .dateYearEnd) ?? SDate(yearStart + 1, 6, 30)
        lastReceiversSync = try c.decodeIfPresent(Int64.self, forKey: .lastReceiversSync) ?? 0
        lastFullSync = try c.decodeIfPresent(Int64.self, forKey: .lastFullSync) ?? 0
        config = try c.decodeIfPresent(ProfileConfig.self, forKey: .config) ?? ProfileConfig()
    }

    public var isParent: Bool { accountName != nil }
    public var accountOwnerName: String { accountName ?? studentNameLong }
    public var currentSemester: Int { semester(for: .today) }
    public var schoolType: SchoolType { loginStoreType.schoolType }

    /// Semestr (1 lub 2) dla podanej daty.
    public func semester(for date: SDate) -> Int { date >= dateSemester2Start ? 2 : 1 }

    /// Czy profil obsługuje daną funkcję.
    public func supports(_ feature: FeatureType) -> Bool { loginStoreType.features.contains(feature) }

    /// Odświeża podtytuł (klasa, rok szkolny, typ konta).
    public mutating func updateSubname() {
        let parts = [studentClassName, "\(studentSchoolYearStart)/\(studentSchoolYearStart + 1)"].compactMap { $0?.notEmptyOrNil }
        subname = parts.joined(separator: " - ") + " " + (isParent ? "(konto rodzica)" : "(konto ucznia)")
    }

    // MARK: Dane e-dziennika — skróty

    public func getStudentData(_ key: String) -> String? { studentData.getString(key) }
    public func getStudentData(_ key: String, default def: Int) -> Int { studentData.getInt(key) ?? def }
    public func getStudentData(_ key: String, default def: Int64) -> Int64 { studentData.getLong(key) ?? def }
    public func getStudentData(_ key: String, default def: Bool) -> Bool { studentData.getBoolean(key) ?? def }
    public mutating func putStudentData(_ key: String, _ value: String?) { studentData.put(key, value) }
    public mutating func putStudentData(_ key: String, _ value: Int?) { studentData.put(key, value) }
    public mutating func putStudentData(_ key: String, _ value: Int64?) { studentData.put(key, value) }
    public mutating func putStudentData(_ key: String, _ value: Bool?) { studentData.put(key, value) }
    public mutating func putStudentData(_ key: String, _ value: JSON?) { studentData.put(key, value) }
}

/// Dane logowania wspólne dla jednego lub wielu profili.
/// Na iOS przechowywane w pęku kluczy (Keychain).
public struct LoginStore: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var type: LoginType
    public var mode: LoginMode
    public var data: JSONDict

    public init(id: Int, type: LoginType, mode: LoginMode, data: JSONDict = [:]) {
        self.id = id
        self.type = type
        self.mode = mode
        self.data = data
    }

    public func hasLoginData(_ key: String) -> Bool { data[key] != nil }
    public func getLoginData(_ key: String) -> String? { data.getString(key) }
    public func getLoginData(_ key: String, default def: String) -> String { data.getString(key) ?? def }
    public func getLoginData(_ key: String, default def: Int) -> Int { data.getInt(key) ?? def }
    public func getLoginData(_ key: String, default def: Int64) -> Int64 { data.getLong(key) ?? def }
    public func getLoginData(_ key: String, default def: Bool) -> Bool { data.getBoolean(key) ?? def }
    public func getLoginJson(_ key: String) -> JSON? { data[key] }

    public mutating func putLoginData(_ key: String, _ value: String?) { data.put(key, value) }
    public mutating func putLoginData(_ key: String, _ value: Int?) { data.put(key, value) }
    public mutating func putLoginData(_ key: String, _ value: Int64?) { data.put(key, value) }
    public mutating func putLoginData(_ key: String, _ value: Bool?) { data.put(key, value) }
    public mutating func putLoginData(_ key: String, _ value: JSON?) { data.put(key, value) }
    public mutating func removeLoginData(_ key: String) { data.removeValue(forKey: key) }
}
