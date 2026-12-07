//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Odpowiednik klasy `Data` z aplikacji na Androida: kontener, do którego moduł e-dziennika
// zapisuje pobrane dane podczas jednej operacji (synchronizacji, logowania, pobrania wiadomości…).
// Po zakończeniu operacji `SyncManager` scala go z zapisanymi danymi profilu.
//

import Foundation

/// Opis danych do usunięcia przed zapisaniem nowych (odpowiednik `DataRemoveModel`).
public enum RemoveModel: Hashable, Sendable {
    /// Lekcje z zakresu dat (włącznie). `nil` = bez ograniczenia.
    case timetable(from: SDate?, to: SDate?, isExtra: Bool = false)
    /// Oceny: wszystkie lub z semestru, opcjonalnie tylko danego typu.
    case grades(semester: Int?, type: Int?)
    /// Przyszłe (od dzisiaj) wydarzenia z e-dziennika (nie dodane ręcznie).
    case events(type: Int64?, exceptTypes: [Int64]?)
    /// Frekwencja od danej daty.
    case attendance(from: SDate)

    public static func timetableBetween(_ from: SDate, _ to: SDate, isExtra: Bool = false) -> RemoveModel { .timetable(from: from, to: to, isExtra: isExtra) }
    public static func timetableFrom(_ from: SDate, isExtra: Bool = false) -> RemoveModel { .timetable(from: from, to: nil, isExtra: isExtra) }
    public static func timetableTo(_ to: SDate, isExtra: Bool = false) -> RemoveModel { .timetable(from: nil, to: to, isExtra: isExtra) }
    public static var gradesAll: RemoveModel { .grades(semester: nil, type: nil) }
    public static func gradesAllWithType(_ type: Int) -> RemoveModel { .grades(semester: nil, type: type) }
    public static func gradesSemester(_ semester: Int) -> RemoveModel { .grades(semester: semester, type: nil) }
    public static func gradesSemesterWithType(_ semester: Int, _ type: Int) -> RemoveModel { .grades(semester: semester, type: type) }
    public static var eventsFuture: RemoveModel { .events(type: nil, exceptTypes: nil) }
    public static func eventsFutureWithType(_ type: Int64) -> RemoveModel { .events(type: type, exceptTypes: nil) }
    public static func eventsFutureExceptType(_ type: Int64) -> RemoveModel { .events(type: nil, exceptTypes: [type]) }
    public static func eventsFutureExceptTypes(_ types: [Int64]) -> RemoveModel { .events(type: nil, exceptTypes: types) }
    public static func attendanceFrom(_ date: SDate) -> RemoveModel { .attendance(from: date) }
}

/// Postęp operacji.
public struct SyncProgress: Sendable {
    public var fraction: Double
    public var text: String?

    public init(fraction: Double, text: String? = nil) {
        self.fraction = fraction
        self.text = text
    }
}

public final class SyncData: @unchecked Sendable {
    /// Profil, którego dotyczy operacja (`nil` podczas pierwszego logowania).
    public var profile: Profile?
    public var loginStore: LoginStore
    public let http: HTTPClient
    /// Argumenty operacji (np. `weekStart` dla planu lekcji).
    public var arguments: JSON?
    /// Zapisane dotąd dane profilu (tylko do odczytu).
    public let existing: ProfileData?
    /// Funkcje, o które poproszono.
    public var requestedFeatures: Set<FeatureType> = []

    public var onProgress: ((SyncProgress) -> Void)?
    public var isCancelled: Bool = false

    /// Ostrzeżenia (niekrytyczne błędy poszczególnych endpointów).
    public var warnings: [ApiError] = []

    // MARK: Słowniki (wczytywane z zapisanych danych, aktualizowane przez moduł)

    public var teachers: [Int64: Teacher] = [:]
    public var subjects: [Int64: Subject] = [:]
    public var teams: [Int64: Team] = [:]
    public var lessonRanges: [Int: LessonRange] = [:]
    /// Kategorie ocen; klucz: `GradeCategory.key` (typ + id).
    public var gradeCategories: [String: GradeCategory] = [:]
    public var classrooms: [Int64: Classroom] = [:]
    public var attendanceTypes: [Int64: AttendanceType] = [:]
    public var noticeTypes: [Int64: NoticeType] = [:]
    public var eventTypes: [Int64: EventType] = [:]
    public var teacherAbsenceTypes: [Int64: TeacherAbsenceType] = [:]
    /// Pamięć podręczna modułu e-dziennika (zapisywana z profilem), np. lekcje Librusa.
    public var cache: JSONDict = [:]

    /// `true` — zastąp nauczycieli w całości (zamiast tylko dodawać nowych).
    public var teacherReplace = false
    public var eventListReplace = false
    public var messageListReplace = false
    public var announcementListReplace = false

    // MARK: Listy danych pobranych w tej operacji

    public var toRemove: [RemoveModel] = []
    public var lessons: [Lesson] = []
    public var grades: [Grade] = []
    public var events: [Event] = []
    public var notices: [Notice] = []
    public var attendances: [Attendance] = []
    public var announcements: [Announcement] = []
    public var luckyNumbers: [LuckyNumber] = []
    public var teacherAbsences: [TeacherAbsence] = []
    public var messages: [Message] = []
    public var messageRecipients: [MessageRecipient] = []
    /// Odbiorcy dodawani tylko, gdy jeszcze nie istnieją.
    public var messageRecipientsIgnore: [MessageRecipient] = []
    public var metadata: [Metadata] = []
    public var setSeenMetadata: [Metadata] = []
    public var endpointTimers: [Int: EndpointTimer] = [:]

    // MARK: Wyniki operacji specjalnych

    /// Profile utworzone podczas pierwszego logowania.
    public var firstLoginProfiles: [Profile] = []
    /// Pobrany plik (np. załącznik).
    public var downloadedFile: URL?
    /// Dowolny wynik operacji (np. zaktualizowana wiadomość).
    public var result: JSON?

    public init(profile: Profile?, loginStore: LoginStore, http: HTTPClient, existing: ProfileData?, arguments: JSON? = nil) {
        self.profile = profile
        self.loginStore = loginStore
        self.http = http
        self.existing = existing
        self.arguments = arguments
        if let existing {
            for t in existing.teachers { teachers[t.id] = t }
            for s in existing.subjects { subjects[s.id] = s }
            for t in existing.teams { teams[t.id] = t }
            for r in existing.lessonRanges { lessonRanges[r.lessonNumber] = r }
            for c in existing.gradeCategories { gradeCategories[c.key] = c }
            for c in existing.classrooms { classrooms[c.id] = c }
            for t in existing.attendanceTypes { attendanceTypes[t.id] = t }
            for t in existing.noticeTypes { noticeTypes[t.id] = t }
            for t in existing.eventTypes { eventTypes[t.id] = t }
            for t in existing.teacherAbsenceTypes { teacherAbsenceTypes[t.id] = t }
            cache = existing.cache
            endpointTimers = existing.endpointTimers
        }
    }

    public var profileId: Int { profile?.id ?? -1 }

    // MARK: Postęp / anulowanie

    public func progress(_ fraction: Double, _ text: String? = nil) {
        onProgress?(SyncProgress(fraction: fraction, text: text))
    }

    public func checkCancelled() throws {
        if isCancelled || Task.isCancelled { throw ApiError(.cancelled) }
    }

    /// Zapisuje niekrytyczny błąd (synchronizacja jest kontynuowana).
    public func warn(_ error: Error, tag: String? = nil) {
        if var e = error as? ApiError {
            if e.tag == nil { e.tag = tag }
            e.isCritical = false
            warnings.append(e)
        } else {
            warnings.append(ApiError(.unknown, message: error.localizedDescription, tag: tag, isCritical: false))
        }
    }

    // MARK: Liczniki endpointów

    /// Czy endpoint powinien zostać zsynchronizowany teraz.
    public func shouldSync(_ endpointId: Int, feature: FeatureType? = nil) -> Bool {
        guard let timer = endpointTimers[endpointId] else { return true }
        if timer.nextSync == SYNC_ALWAYS { return true }
        if timer.nextSync == SYNC_NEVER { return false }
        if let f = timer.featureType, requestedFeatures.contains(f) { return true }
        return currentTimeMillis() >= timer.nextSync
    }

    /// Ostatnia synchronizacja endpointu (ms).
    public func lastSync(_ endpointId: Int) -> Int64? { endpointTimers[endpointId]?.lastSync }

    /// Zapisuje czas synchronizacji endpointu i planuje następną.
    /// - Parameters:
    ///   - syncIn: za ile sekund (wartości < 10 traktowane jako `SYNC_ALWAYS`/`SYNC_NEVER`).
    ///   - syncAt: dokładny czas następnej synchronizacji (ms).
    public func setSyncNext(_ endpointId: Int, syncIn: Int64? = nil, syncAt: Int64? = nil, forceFeature: FeatureType? = nil) {
        var timer = EndpointTimer(profileId: profileId, endpointId: endpointId)
        timer.lastSync = currentTimeMillis()
        if let syncIn {
            timer.nextSync = syncIn < 10 ? syncIn : currentTimeMillis() + syncIn * 1000
        }
        if let syncAt { timer.nextSync = syncAt }
        timer.featureType = forceFeature
        endpointTimers[endpointId] = timer
    }

    // MARK: Metadane

    public func addMetadata(_ type: MetadataType, _ id: Int64, seen: Bool? = nil, notified: Bool? = nil) {
        let empty = profile?.empty ?? true
        metadata.append(Metadata(profileId: profileId, thingType: type, thingId: id, seen: seen ?? empty, notified: notified ?? empty))
    }

    // MARK: Pomocnicze — nauczyciele, przedmioty, zespoły

    public var teamClass: Team? { teams.values.singleOrNil { $0.type == Team.typeClass } }

    @discardableResult
    public func getSubject(id: Int64?, name: String, shortName: String? = nil) -> Subject {
        if let id, let s = subjects[id] { return s }
        if let s = subjects.values.first(where: { $0.longName == name }) { return s }
        if let s = subjects.values.first(where: { $0.shortName == name }) { return s }
        let s = Subject(profileId: profileId, id: id ?? name.crc32, longName: name, shortName: shortName ?? name)
        subjects[s.id] = s
        return s
    }

    @discardableResult
    public func getTeam(id: Int64?, name: String, schoolCode: String, isTeamClass: Bool = false) -> Team {
        if isTeamClass, let tc = teamClass { return tc }
        if let id, let t = teams[id] { return t }
        let plain = name.replacingOccurrences(of: " ", with: "")
        if var t = teams.values.first(where: { $0.name.replacingOccurrences(of: " ", with: "") == plain }) {
            if let id, id != t.id {
                teams.removeValue(forKey: t.id)
                t.id = id
                teams[id] = t
            }
            return t
        }
        let t = Team(profileId: profileId, id: id ?? name.crc32, name: name,
                     type: isTeamClass ? Team.typeClass : Team.typeVirtual, code: "\(schoolCode):\(name)", teacherId: -1)
        teams[t.id] = t
        return t
    }

    @discardableResult
    public func getTeacher(firstName: String, lastName: String, loginId: String? = nil, id: Int64? = nil) -> Teacher {
        let full = "\(firstName) \(lastName)".fixName()
        let existing = teachers.values.singleOrNil { $0.fullName == full }
        return validateTeacher(existing, firstName: firstName, lastName: lastName, loginId: loginId, id: id)
    }

    @discardableResult
    public func getTeacher(firstNameChar: Character, lastName: String, loginId: String? = nil) -> Teacher {
        let existing = teachers.values.singleOrNil { $0.shortName.lowercased() == "\(firstNameChar).\(lastName)".lowercased() }
        return validateTeacher(existing, firstName: String(firstNameChar), lastName: lastName, loginId: loginId, id: nil)
    }

    @discardableResult
    public func getTeacherByLastFirst(_ nameLastFirst: String, loginId: String? = nil) -> Teacher {
        let normalized = nameLastFirst.fixName()
        let existing = teachers.values.singleOrNil { $0.fullNameLastFirst == normalized }
        let parts = nameLastFirst.fixWhiteSpaces().split(separator: " ", maxSplits: 1).map(String.init)
        if parts.count == 1 { return validateTeacher(existing, firstName: parts[0], lastName: "", loginId: loginId, id: nil) }
        return validateTeacher(existing, firstName: parts[safe: 1] ?? "", lastName: parts[safe: 0] ?? "", loginId: loginId, id: nil)
    }

    @discardableResult
    public func getTeacherByFirstLast(_ nameFirstLast: String, loginId: String? = nil) -> Teacher {
        let normalized = nameFirstLast.fixName()
        let existing = teachers.values.singleOrNil { $0.fullName == normalized }
        let parts = nameFirstLast.fixWhiteSpaces().split(separator: " ", maxSplits: 1).map(String.init)
        if parts.count == 1 { return validateTeacher(existing, firstName: parts[0], lastName: "", loginId: loginId, id: nil) }
        return validateTeacher(existing, firstName: parts[safe: 0] ?? "", lastName: parts[safe: 1] ?? "", loginId: loginId, id: nil)
    }

    /// „J.Kowalski” lub „J. Kowalski”.
    @discardableResult
    public func getTeacherByFDotLast(_ name: String, loginId: String? = nil) -> Teacher {
        let parts = name.split(separator: ".", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 1 || parts[0].isEmpty { return getTeacher(firstName: parts[0], lastName: "", loginId: loginId) }
        return getTeacher(firstNameChar: parts[0].first!, lastName: parts[1], loginId: loginId)
    }

    private func validateTeacher(_ teacher: Teacher?, firstName: String, lastName: String, loginId: String?, id: Int64?) -> Teacher {
        var t = teacher ?? {
            var n = Teacher(profileId: profileId, id: -1, name: firstName, surname: lastName, loginId: loginId)
            n.id = id ?? n.fullName.crc32
            return n
        }()
        if let loginId { t.loginId = loginId }
        if firstName.count > 1 { t.name = firstName }
        t.surname = lastName
        teachers[t.id] = t
        return t
    }

    /// Nauczyciel o podanym ID (lub `nil`).
    public func teacher(_ id: Int64?) -> Teacher? { id.flatMap { teachers[$0] } }

    /// Kategoria ocen o podanym ID i typie.
    public func gradeCategory(_ id: Int64, type: Int) -> GradeCategory? { gradeCategories["\(type):\(id)"] }

    public func addGradeCategory(_ category: GradeCategory) { gradeCategories[category.key] = category }

    /// Czy trzeba pobrać szczęśliwy numerek (brak numerka na dziś i przyszłość).
    public func shouldSyncLuckyNumber() -> Bool {
        let today = SDate.today
        let stored = (existing?.luckyNumbers ?? []) + luckyNumbers
        return !stored.contains { $0.date >= today }
    }
}
