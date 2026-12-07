//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Wszystkie dane jednego profilu, zapisywane jako jeden plik JSON.
// `apply(_:)` odtwarza semantykę zapisu z `Data.saveData()` i DAO z aplikacji na Androida.
//

import Foundation

public struct ProfileData: Codable, Sendable {
    public var profileId: Int

    public var teachers: [Teacher] = []
    public var subjects: [Subject] = []
    public var teams: [Team] = []
    public var lessonRanges: [LessonRange] = []
    public var gradeCategories: [GradeCategory] = []
    public var classrooms: [Classroom] = []
    public var attendanceTypes: [AttendanceType] = []
    public var noticeTypes: [NoticeType] = []
    public var eventTypes: [EventType] = []
    public var teacherAbsenceTypes: [TeacherAbsenceType] = []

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
    public var notes: [Note] = []

    /// Metadane (przeczytane / powiadomione), klucz: `Metadata.key`.
    public var metadata: [String: Metadata] = [:]
    public var endpointTimers: [Int: EndpointTimer] = [:]
    public var cache: JSONDict = [:]

    public init(profileId: Int) {
        self.profileId = profileId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func d<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? def }
        profileId = try c.decode(Int.self, forKey: .profileId)
        teachers = d(.teachers, [])
        subjects = d(.subjects, [])
        teams = d(.teams, [])
        lessonRanges = d(.lessonRanges, [])
        gradeCategories = d(.gradeCategories, [])
        classrooms = d(.classrooms, [])
        attendanceTypes = d(.attendanceTypes, [])
        noticeTypes = d(.noticeTypes, [])
        eventTypes = d(.eventTypes, [])
        teacherAbsenceTypes = d(.teacherAbsenceTypes, [])
        lessons = d(.lessons, [])
        grades = d(.grades, [])
        events = d(.events, [])
        notices = d(.notices, [])
        attendances = d(.attendances, [])
        announcements = d(.announcements, [])
        luckyNumbers = d(.luckyNumbers, [])
        teacherAbsences = d(.teacherAbsences, [])
        messages = d(.messages, [])
        messageRecipients = d(.messageRecipients, [])
        notes = d(.notes, [])
        metadata = d(.metadata, [:])
        endpointTimers = d(.endpointTimers, [:])
        cache = d(.cache, [:])
    }

    // MARK: - Odczyt

    public func teacher(_ id: Int64?) -> Teacher? { id.flatMap { tid in teachers.first { $0.id == tid } } }
    public func subject(_ id: Int64?) -> Subject? { id.flatMap { sid in subjects.first { $0.id == sid } } }
    public func team(_ id: Int64?) -> Team? { id.flatMap { tid in teams.first { $0.id == tid } } }
    public func eventType(_ id: Int64) -> EventType? { eventTypes.first { $0.id == id } }

    public func metadata(_ type: MetadataType, _ id: Int64) -> Metadata? { metadata[Metadata.key(type, id)] }
    public func isSeen(_ type: MetadataType, _ id: Int64) -> Bool { metadata(type, id)?.seen ?? true }

    public mutating func setSeen(_ type: MetadataType, _ id: Int64, _ seen: Bool = true) {
        let key = Metadata.key(type, id)
        if var m = metadata[key] {
            m.seen = seen
            if seen { m.notified = true }
            metadata[key] = m
        } else {
            metadata[key] = Metadata(profileId: profileId, thingType: type, thingId: id, seen: seen, notified: true)
        }
    }

    public mutating func setAllSeen(_ type: MetadataType) {
        for (k, var m) in metadata where m.thingType == type && !m.seen {
            m.seen = true
            m.notified = true
            metadata[k] = m
        }
    }

    public func unseenCount(_ type: MetadataType) -> Int {
        metadata.values.filter { $0.thingType == type && !$0.seen }.count
    }

    /// Lekcje danego dnia (bez znaczników „brak lekcji”), posortowane.
    public func lessons(on date: SDate) -> [Lesson] {
        lessons.filter { $0.displayDate == date && $0.type != Lesson.typeNoLessons }
            .sorted { ($0.displayStartTime?.value ?? 0, $0.displayLessonNumber ?? 0) < ($1.displayStartTime?.value ?? 0, $1.displayLessonNumber ?? 0) }
    }

    /// Czy plan lekcji na dany dzień został pobrany (zawiera lekcje lub znacznik „brak lekcji”).
    public func hasTimetable(for date: SDate) -> Bool {
        lessons.contains { $0.displayDate == date || ($0.type == Lesson.typeNoLessons && $0.date == date) }
    }

    public func events(on date: SDate) -> [Event] {
        events.filter { $0.date == date && !$0.blacklisted }.sorted { ($0.time?.value ?? 0) < ($1.time?.value ?? 0) }
    }

    public func luckyNumber(for date: SDate) -> LuckyNumber? { luckyNumbers.first { $0.date == date } }

    /// Najbliższy szczęśliwy numerek (dziś lub w przyszłości).
    public var nextLuckyNumber: LuckyNumber? {
        let today = SDate.today
        return luckyNumbers.filter { $0.date >= today }.min { $0.date < $1.date }
    }

    public func recipients(of messageId: Int64) -> [MessageRecipient] {
        messageRecipients.filter { $0.messageId == messageId }
    }

    // MARK: - Scalanie wyników synchronizacji

    /// Scala dane z operacji. Zwraca metadane nowych elementów, o których należy powiadomić.
    @discardableResult
    public mutating func apply(_ sync: SyncData) -> [Metadata] {
        let today = SDate.today

        // Słowniki — zawsze w całości (moduł wczytał je na początku operacji)
        if sync.teacherReplace {
            teachers = Array(sync.teachers.values)
        } else {
            var map = Dictionary(teachers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for (id, t) in sync.teachers { map[id] = t }
            teachers = Array(map.values)
        }
        teachers.sort { $0.fullName < $1.fullName }
        subjects = Array(sync.subjects.values).sorted { $0.longName.localizedCompare($1.longName) == .orderedAscending }
        teams = Array(sync.teams.values)
        lessonRanges = Array(sync.lessonRanges.values).sorted { $0.lessonNumber < $1.lessonNumber }
        gradeCategories = Array(sync.gradeCategories.values)
        if !sync.classrooms.isEmpty { classrooms = Array(sync.classrooms.values) }
        if !sync.attendanceTypes.isEmpty { attendanceTypes = Array(sync.attendanceTypes.values).sorted() }
        if !sync.noticeTypes.isEmpty { noticeTypes = Array(sync.noticeTypes.values) }
        if !sync.eventTypes.isEmpty {
            var map = Dictionary(eventTypes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for (id, t) in sync.eventTypes { map[id] = t }
            eventTypes = Array(map.values).sorted { $0.order < $1.order }
        }
        if !sync.teacherAbsenceTypes.isEmpty { teacherAbsenceTypes = Array(sync.teacherAbsenceTypes.values) }
        cache = sync.cache
        for (k, v) in sync.endpointTimers { endpointTimers[k] = v }

        // Usuwanie danych zgodnie z modelami usuwania
        var eventsNotKept = Set<Int64>()
        for model in sync.toRemove {
            switch model {
            case let .timetable(from, to, isExtra):
                lessons.removeAll { l in
                    guard l.isExtra == isExtra, l.type != Lesson.typeNoLessons else {
                        // znaczniki „brak lekcji” z zakresu też usuwamy
                        if l.type == Lesson.typeNoLessons, let d = l.date { return ProfileData.inRange(d, from, to) && !isExtra }
                        return false
                    }
                    let useOld = l.type == Lesson.typeShiftedSource || l.type == Lesson.typeCancelled
                    guard let d = useOld ? l.oldDate : l.date else { return false }
                    return ProfileData.inRange(d, from, to)
                }
            case let .grades(semester, type):
                grades.removeAll { g in
                    (semester == nil || g.semester == semester) && (type == nil || g.type == type)
                }
            case let .events(type, exceptTypes):
                // tylko oznaczamy — po scaleniu usuwamy te, które nie przyszły ponownie
                // (dzięki temu zachowujemy pola użytkownika, np. „wykonane”)
                for e in events {
                    guard !e.addedManually, e.date >= today else { continue }
                    if let type, e.type != type { continue }
                    if let exceptTypes, exceptTypes.contains(e.type) { continue }
                    eventsNotKept.insert(e.id)
                }
            case let .attendance(from):
                attendances.removeAll { $0.date >= from }
            }
        }

        // Lekcje — zastępowanie po ID; znaczniki „brak lekcji” zastępują dzień
        upsert(&lessons, sync.lessons, id: \.id)

        // Oceny
        upsert(&grades, sync.grades, id: \.id)

        // Wydarzenia — zachowujemy pola użytkownika
        mergeEvents(sync.events, forceReplace: sync.eventListReplace)
        if !eventsNotKept.isEmpty {
            let newIds = Set(sync.events.map(\.id))
            events.removeAll { eventsNotKept.contains($0.id) && !newIds.contains($0.id) }
        }

        // Uwagi — przy niepustej liście zastępujemy w całości
        if !sync.notices.isEmpty { notices = sync.notices }

        upsert(&attendances, sync.attendances, id: \.id)
        mergeAnnouncements(sync.announcements, forceReplace: sync.announcementListReplace)
        upsert(&luckyNumbers, sync.luckyNumbers, id: \.date)
        upsert(&teacherAbsences, sync.teacherAbsences, id: \.id)
        mergeMessages(sync.messages, forceReplace: sync.messageListReplace)

        // Odbiorcy wiadomości
        if !sync.messageRecipients.isEmpty {
            for r in sync.messageRecipients {
                messageRecipients.removeAll { $0.messageId == r.messageId && $0.id == r.id }
                messageRecipients.append(r)
            }
        }
        for r in sync.messageRecipientsIgnore where !messageRecipients.contains(where: { $0.messageId == r.messageId && $0.id == r.id }) {
            messageRecipients.append(r)
        }

        // Metadane — dodawane tylko, gdy nie istnieją
        var newlyAdded: [Metadata] = []
        for m in sync.metadata where metadata[m.key] == nil {
            metadata[m.key] = m
            if !m.notified { newlyAdded.append(m) }
        }
        // jak `MetadataDao.setSeen` na Androidzie: aktualizacja istniejących, wstawienie nowych z ich flagą `notified`
        for m in sync.setSeenMetadata {
            if metadata[m.key] != nil {
                setSeen(m.thingType, m.thingId, m.seen)
            } else {
                metadata[m.key] = m
                if !m.notified { newlyAdded.append(m) }
            }
        }

        // Sprzątanie metadanych usuniętych elementów (tylko dla typów, które łatwo sprawdzić)
        pruneMetadata()

        return newlyAdded
    }

    private static func inRange(_ d: SDate, _ from: SDate?, _ to: SDate?) -> Bool {
        if let from, d < from { return false }
        if let to, d > to { return false }
        return true
    }

    private func upsert<T, K: Hashable>(_ list: inout [T], _ items: [T], id: KeyPath<T, K>) {
        guard !items.isEmpty else { return }
        var index: [K: Int] = [:]
        for (i, e) in list.enumerated() { index[e[keyPath: id]] = i }
        for item in items {
            let k = item[keyPath: id]
            if let i = index[k] {
                list[i] = item
            } else {
                index[k] = list.count
                list.append(item)
            }
        }
    }

    private mutating func mergeEvents(_ items: [Event], forceReplace: Bool) {
        guard !items.isEmpty else { return }
        var index: [Int64: Int] = [:]
        for (i, e) in events.enumerated() { index[e.id] = i }
        for var item in items {
            if let i = index[item.id] {
                let old = events[i]
                if old.addedManually && !item.addedManually && !forceReplace { continue }
                if !forceReplace {
                    item.isDone = old.isDone
                    item.blacklisted = old.blacklisted
                    if item.homeworkBody == nil, old.homeworkBody != nil {
                        item.homeworkBody = old.homeworkBody
                        item.isDownloaded = old.isDownloaded
                    }
                    if item.attachmentIds == nil {
                        item.attachmentIds = old.attachmentIds
                        item.attachmentNames = old.attachmentNames
                    }
                    if item.color == nil { item.color = old.color }
                }
                events[i] = item
            } else {
                index[item.id] = events.count
                events.append(item)
            }
        }
    }

    private mutating func mergeMessages(_ items: [Message], forceReplace: Bool) {
        guard !items.isEmpty else { return }
        var index: [Int64: Int] = [:]
        for (i, e) in messages.enumerated() { index[e.id] = i }
        for var item in items {
            if let i = index[item.id] {
                let old = messages[i]
                if !forceReplace {
                    if item.body == nil { item.body = old.body }
                    item.isStarred = old.isStarred
                    if item.attachmentIds == nil {
                        item.attachmentIds = old.attachmentIds
                        item.attachmentNames = old.attachmentNames
                        item.attachmentSizes = old.attachmentSizes
                    }
                    item.hasAttachmentsFlag = item.hasAttachmentsFlag || old.hasAttachmentsFlag
                    if item.senderId == nil { item.senderId = old.senderId }
                }
                messages[i] = item
            } else {
                index[item.id] = messages.count
                messages.append(item)
            }
        }
    }

    private mutating func mergeAnnouncements(_ items: [Announcement], forceReplace: Bool) {
        guard !items.isEmpty else { return }
        var index: [Int64: Int] = [:]
        for (i, e) in announcements.enumerated() { index[e.id] = i }
        for var item in items {
            if let i = index[item.id] {
                if !forceReplace, item.text == nil { item.text = announcements[i].text }
                announcements[i] = item
            } else {
                index[item.id] = announcements.count
                announcements.append(item)
            }
        }
    }

    private mutating func pruneMetadata() {
        let gradeIds = Set(grades.map(\.id))
        let eventIds = Set(events.map(\.id))
        let attendanceIds = Set(attendances.map(\.id))
        let noticeIds = Set(notices.map(\.id))
        metadata = metadata.filter { _, m in
            switch m.thingType {
            case .grade: return gradeIds.contains(m.thingId)
            case .event, .homework: return eventIds.contains(m.thingId)
            case .attendance: return attendanceIds.contains(m.thingId)
            case .notice: return noticeIds.contains(m.thingId) || notices.isEmpty
            default: return true
            }
        }
    }

    // MARK: - Zmiany wprowadzane przez użytkownika

    public mutating func upsertEvent(_ event: Event) {
        if let i = events.firstIndex(where: { $0.id == event.id }) {
            events[i] = event
        } else {
            events.append(event)
        }
    }

    public mutating func removeEvent(id: Int64) {
        events.removeAll { $0.id == id }
        metadata.removeValue(forKey: Metadata.key(.event, id))
        metadata.removeValue(forKey: Metadata.key(.homework, id))
    }

    public mutating func updateMessage(_ message: Message) {
        if let i = messages.firstIndex(where: { $0.id == message.id }) { messages[i] = message }
    }

    public mutating func upsertNote(_ note: Note) {
        if let i = notes.firstIndex(where: { $0.id == note.id }) { notes[i] = note } else { notes.append(note) }
    }

    public mutating func removeNote(id: Int64) { notes.removeAll { $0.id == id } }

    /// Usuwa wszystkie dane pobrane z e-dziennika (zostawia wydarzenia i notatki dodane ręcznie).
    public mutating func clearRegisterData() {
        let manual = events.filter { $0.addedManually }
        let keptNotes = notes
        self = ProfileData(profileId: profileId)
        events = manual
        notes = keptNotes
    }
}
