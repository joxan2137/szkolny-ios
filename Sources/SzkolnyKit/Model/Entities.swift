//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Modele danych odpowiadające encjom bazy danych aplikacji na Androida.
// Kolory są przechowywane jako liczby ARGB (jak na Androidzie); warstwa UI konwertuje je na `Color`.
//

import Foundation

// MARK: - Ocena

public struct Grade: Codable, Hashable, Identifiable, Sendable {
    public static let typeNormal = 0
    public static let typeSemester1Proposed = 1
    public static let typeSemester1Final = 2
    public static let typeSemester2Proposed = 3
    public static let typeSemester2Final = 4
    public static let typeYearProposed = 5
    public static let typeYearFinal = 6
    public static let typePointAvg = 10
    public static let typePointSum = 20
    public static let typeDescriptive = 30
    public static let typeDescriptiveText = 31
    public static let typeText = 40
    public static let typeNoGrade = 100

    public var profileId: Int
    public var id: Int64
    public var name: String
    public var type: Int
    public var value: Float
    public var weight: Float
    public var color: Int
    public var category: String?
    public var description: String?
    public var comment: String?
    public var semester: Int
    public var teacherId: Int64
    public var subjectId: Int64
    /// Czas dodania (ms).
    public var addedDate: Int64

    public var valueMax: Float?
    public var classAverage: Float?
    /// Dla ocen poprawionych — identyfikator nowej (poprawiającej) oceny.
    public var parentId: Int64?
    /// Czy ocena jest poprawą innej oceny.
    public var isImprovement: Bool = false

    public init(profileId: Int, id: Int64, name: String, type: Int, value: Float, weight: Float, color: Int,
                category: String?, description: String?, comment: String?, semester: Int, teacherId: Int64,
                subjectId: Int64, addedDate: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        self.profileId = profileId
        self.id = id
        self.name = name
        self.type = type
        self.value = value
        self.weight = weight
        self.color = color
        self.category = category
        self.description = description
        self.comment = comment
        self.semester = semester
        self.teacherId = teacherId
        self.subjectId = subjectId
        self.addedDate = addedDate
    }

    public var isImproved: Bool { (parentId ?? -1) != -1 }

    public var isFinalType: Bool { (Grade.typeSemester1Proposed...Grade.typeYearFinal).contains(type) }
}

// MARK: - Lekcja (plan lekcji)

public struct Lesson: Codable, Hashable, Identifiable, Sendable {
    public static let typeNoLessons = -1
    public static let typeNormal = 0
    public static let typeCancelled = 1
    public static let typeChange = 2
    public static let typeShiftedSource = 3
    public static let typeShiftedTarget = 4

    public var profileId: Int
    public var id: Int64
    public var type: Int = Lesson.typeNormal

    public var date: SDate?
    public var lessonNumber: Int?
    public var startTime: STime?
    public var endTime: STime?
    public var subjectId: Int64?
    public var teacherId: Int64?
    public var teamId: Int64?
    public var classroom: String?

    public var oldDate: SDate?
    public var oldLessonNumber: Int?
    public var oldStartTime: STime?
    public var oldEndTime: STime?
    public var oldSubjectId: Int64?
    public var oldTeacherId: Int64?
    public var oldTeamId: Int64?
    public var oldClassroom: String?

    public var isExtra: Bool = false
    /// Stabilny identyfikator lekcji (czas rozpoczęcia w ms), niezależny od profilu.
    public var ownerId: Int64 = 0
    public var color: Int?

    public init(profileId: Int, id: Int64) {
        self.profileId = profileId
        self.id = id
    }

    public var displayDate: SDate? { type == Lesson.typeShiftedSource ? oldDate : (date ?? oldDate) }
    public var displayStartTime: STime? { type == Lesson.typeShiftedSource ? oldStartTime : (startTime ?? oldStartTime) }
    public var displayEndTime: STime? { type == Lesson.typeShiftedSource ? oldEndTime : (endTime ?? oldEndTime) }
    public var displayLessonNumber: Int? { type == Lesson.typeShiftedSource ? oldLessonNumber : (lessonNumber ?? oldLessonNumber) }
    public var displaySubjectId: Int64? { type == Lesson.typeShiftedSource || type == Lesson.typeCancelled ? (oldSubjectId ?? subjectId) : (subjectId ?? oldSubjectId) }
    public var displayTeacherId: Int64? { type == Lesson.typeShiftedSource || type == Lesson.typeCancelled ? (oldTeacherId ?? teacherId) : (teacherId ?? oldTeacherId) }
    public var displayTeamId: Int64? { type == Lesson.typeShiftedSource || type == Lesson.typeCancelled ? (oldTeamId ?? teamId) : (teamId ?? oldTeamId) }
    public var displayClassroom: String? { type == Lesson.typeShiftedSource || type == Lesson.typeCancelled ? (oldClassroom ?? classroom) : (classroom ?? oldClassroom) }

    public var isCancelled: Bool { type == Lesson.typeCancelled || type == Lesson.typeShiftedSource }
    public var isChange: Bool { type == Lesson.typeChange || type == Lesson.typeShiftedTarget }

    /// Deterministyczny skrót pól lekcji (odpowiednik `hashCode()` z Androida — bez ID).
    public var contentHash: Int {
        var h = FNV1a()
        h.combine(profileId)
        h.combine(type)
        h.combine(date?.value ?? 0)
        h.combine(startTime?.value ?? 0)
        h.combine(endTime?.value ?? 0)
        h.combine(subjectId ?? 0)
        h.combine(teacherId ?? 0)
        h.combine(teamId ?? 0)
        h.combine(classroom ?? "")
        h.combine(oldDate?.value ?? 0)
        h.combine(oldStartTime?.value ?? 0)
        h.combine(oldEndTime?.value ?? 0)
        h.combine(oldSubjectId ?? 0)
        h.combine(oldTeacherId ?? 0)
        h.combine(oldTeamId ?? 0)
        h.combine(oldClassroom ?? "")
        return Int(truncatingIfNeeded: h.value)
    }

    /// Buduje ID lekcji na podstawie daty/godziny i zawartości.
    public func buildId() -> Int64 {
        let ts = displayDate?.combine(with: displayStartTime) ?? 0
        return ts / 6 * 10 + Int64(contentHash & 0xFFFF)
    }

    public func buildOwnerId() -> Int64 {
        displayDate?.combine(with: displayStartTime) ?? 0
    }
}

/// Deterministyczna funkcja skrótu FNV-1a (Hasher w Swift jest losowany przy każdym uruchomieniu).
public struct FNV1a {
    public private(set) var value: UInt64 = 0xcbf29ce484222325
    public init() {}
    public mutating func combine(_ bytes: [UInt8]) {
        for b in bytes {
            value ^= UInt64(b)
            value = value &* 0x100000001b3
        }
    }
    public mutating func combine(_ s: String) { combine(Array(s.utf8)); combine([0]) }
    public mutating func combine(_ i: Int) { combine(Int64(i)) }
    public mutating func combine(_ i: Int64) {
        var v = i.littleEndian
        combine(withUnsafeBytes(of: &v) { Array($0) })
    }
    public static func hash(_ s: String) -> UInt64 {
        var h = FNV1a()
        h.combine(Array(s.utf8))
        return h.value
    }
}

// MARK: - Wydarzenie / zadanie domowe

public struct Event: Codable, Hashable, Identifiable, Sendable {
    public static let typeElearning: Int64 = -5
    public static let typeUndefined: Int64 = -2
    public static let typeHomework: Int64 = -1
    public static let typeDefault: Int64 = 0
    public static let typeExam: Int64 = 1
    public static let typeShortQuiz: Int64 = 2
    public static let typeEssay: Int64 = 3
    public static let typeProject: Int64 = 4
    public static let typePtMeeting: Int64 = 5
    public static let typeExcursion: Int64 = 6
    public static let typeReading: Int64 = 7
    public static let typeClassEvent: Int64 = 8
    public static let typeInformation: Int64 = 9

    public static let colorElearning = Int(bitPattern: 0xfff57f17)
    public static let colorHomework = Int(bitPattern: 0xff795548)
    public static let colorDefault = Int(bitPattern: 0xffffc107)
    public static let colorExam = Int(bitPattern: 0xfff44336)
    public static let colorShortQuiz = Int(bitPattern: 0xff76ff03)
    public static let colorEssay = Int(bitPattern: 0xff4050b5)
    public static let colorProject = Int(bitPattern: 0xff673ab7)
    public static let colorPtMeeting = Int(bitPattern: 0xff90caf9)
    public static let colorExcursion = Int(bitPattern: 0xff4caf50)
    public static let colorReading = Int(bitPattern: 0xffffeb3b)
    public static let colorClassEvent = Int(bitPattern: 0xff388e3c)
    public static let colorInformation = Int(bitPattern: 0xff039be5)

    public var profileId: Int
    public var id: Int64
    public var date: SDate
    public var time: STime?
    public var topic: String
    public var color: Int?
    public var type: Int64
    public var teacherId: Int64
    public var subjectId: Int64
    public var teamId: Int64
    public var addedDate: Int64

    /// Dodane ręcznie przez użytkownika.
    public var addedManually: Bool = false
    public var sharedBy: String?
    public var sharedByName: String?
    public var blacklisted: Bool = false
    public var isDone: Bool = false
    /// Czy pełna treść jest już pobrana.
    public var isDownloaded: Bool = true
    /// Treść zadania domowego (gdy nie mieści się w temacie).
    public var homeworkBody: String?
    public var attachmentIds: [Int64]?
    public var attachmentNames: [String]?

    public init(profileId: Int, id: Int64, date: SDate, time: STime?, topic: String, color: Int?, type: Int64,
                teacherId: Int64, subjectId: Int64, teamId: Int64,
                addedDate: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        self.profileId = profileId
        self.id = id
        self.date = date
        self.time = time
        self.topic = topic
        self.color = color
        self.type = type
        self.teacherId = teacherId
        self.subjectId = subjectId
        self.teamId = teamId
        self.addedDate = addedDate
    }

    public var isHomework: Bool { type == Event.typeHomework }
    public var hasAttachments: Bool { !(attachmentIds ?? []).isEmpty }
    public var isShared: Bool { sharedBy != nil }

    public mutating func addAttachment(id: Int64, name: String) {
        attachmentIds = (attachmentIds ?? []) + [id]
        attachmentNames = (attachmentNames ?? []) + [name]
    }
}

public struct EventType: Codable, Hashable, Identifiable, Sendable {
    public static let sourceDefault = 0
    public static let sourceRegister = 1
    public static let sourceCustom = 2
    public static let sourceShared = 3

    public var profileId: Int
    public var id: Int64
    public var name: String
    public var color: Int
    public var order: Int
    public var source: Int

    public init(profileId: Int, id: Int64, name: String, color: Int, order: Int? = nil, source: Int = EventType.sourceRegister) {
        self.profileId = profileId
        self.id = id
        self.name = name
        self.color = color
        self.order = order ?? Int(id)
        self.source = source
    }

    /// Domyślne typy wydarzeń (jak w aplikacji na Androida).
    public static func defaults(profileId: Int) -> [EventType] {
        [
            EventType(profileId: profileId, id: Event.typeHomework, name: "zadanie domowe", color: Event.colorHomework, source: sourceDefault),
            EventType(profileId: profileId, id: Event.typeDefault, name: "wydarzenie", color: Event.colorDefault, source: sourceDefault),
            EventType(profileId: profileId, id: Event.typeExam, name: "sprawdzian", color: Event.colorExam, source: sourceDefault),
            EventType(profileId: profileId, id: Event.typeShortQuiz, name: "kartkówka", color: Event.colorShortQuiz, source: sourceDefault),
            EventType(profileId: profileId, id: Event.typeEssay, name: "wypracowanie", color: Event.colorEssay, source: sourceDefault),
            EventType(profileId: profileId, id: Event.typeProject, name: "projekt", color: Event.colorProject, source: sourceDefault),
            EventType(profileId: profileId, id: Event.typePtMeeting, name: "wywiadówka", color: Event.colorPtMeeting, source: sourceDefault),
            EventType(profileId: profileId, id: Event.typeExcursion, name: "wycieczka", color: Event.colorExcursion, source: sourceDefault),
            EventType(profileId: profileId, id: Event.typeReading, name: "lektura", color: Event.colorReading, source: sourceDefault),
            EventType(profileId: profileId, id: Event.typeClassEvent, name: "wydarzenie klasowe", color: Event.colorClassEvent, source: sourceDefault),
            EventType(profileId: profileId, id: Event.typeInformation, name: "informacja", color: Event.colorInformation, source: sourceDefault),
            EventType(profileId: profileId, id: Event.typeElearning, name: "lekcja online", color: Event.colorElearning, source: sourceDefault),
        ]
    }
}

// MARK: - Frekwencja

public struct Attendance: Codable, Hashable, Identifiable, Sendable {
    public static let typeUnknown = -1
    public static let typePresent = 0
    public static let typePresentCustom = 10
    public static let typeAbsent = 1
    public static let typeAbsentExcused = 2
    public static let typeReleased = 3
    public static let typeBelated = 4
    public static let typeBelatedExcused = 5
    public static let typeDayFree = 6

    public var profileId: Int
    public var id: Int64
    /// Typ bazowy używany do statystyk.
    public var baseType: Int
    /// Pełna nazwa typu z e-dziennika.
    public var typeName: String
    /// Krótka nazwa wyświetlana domyślnie.
    public var typeShort: String
    /// Symbol, jaki pokazuje e-dziennik.
    public var typeSymbol: String
    /// Kolor z e-dziennika (nil = domyślny).
    public var typeColor: Int?
    public var date: SDate
    public var startTime: STime?
    public var semester: Int
    public var teacherId: Int64
    public var subjectId: Int64
    public var addedDate: Int64

    public var lessonTopic: String?
    public var lessonNumber: Int?
    public var isCounted: Bool = true

    public init(profileId: Int, id: Int64, baseType: Int, typeName: String, typeShort: String, typeSymbol: String,
                typeColor: Int?, date: SDate, startTime: STime?, semester: Int, teacherId: Int64, subjectId: Int64,
                addedDate: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        self.profileId = profileId
        self.id = id
        self.baseType = baseType
        self.typeName = typeName
        self.typeShort = typeShort
        self.typeSymbol = typeSymbol
        self.typeColor = typeColor
        self.date = date
        self.startTime = startTime
        self.semester = semester
        self.teacherId = teacherId
        self.subjectId = subjectId
        self.addedDate = addedDate
    }

    public var typeObject: AttendanceType {
        var t = AttendanceType(profileId: profileId, id: Int64(baseType), baseType: baseType, typeName: typeName,
                               typeShort: typeShort, typeSymbol: typeSymbol, typeColor: typeColor)
        t.isCounted = isCounted
        return t
    }
}

public struct AttendanceType: Codable, Hashable, Identifiable, Comparable, Sendable {
    public var profileId: Int
    public var id: Int64
    public var baseType: Int
    public var typeName: String
    public var typeShort: String
    public var typeSymbol: String
    public var typeColor: Int?
    public var isCounted: Bool = true

    public init(profileId: Int, id: Int64, baseType: Int, typeName: String, typeShort: String, typeSymbol: String, typeColor: Int?) {
        self.profileId = profileId
        self.id = id
        self.baseType = baseType
        self.typeName = typeName
        self.typeShort = typeShort
        self.typeSymbol = typeSymbol
        self.typeColor = typeColor
    }

    /// Kolejność na pasku frekwencji.
    public var sortOrder: Int {
        switch baseType {
        case Attendance.typeDayFree: return 0
        case Attendance.typePresent: return 1
        case Attendance.typePresentCustom: return 2
        case Attendance.typeUnknown: return 3
        case Attendance.typeBelatedExcused: return 4
        case Attendance.typeBelated: return 5
        case Attendance.typeReleased: return 6
        case Attendance.typeAbsentExcused: return 7
        case Attendance.typeAbsent: return 8
        default: return 9
        }
    }

    public static func < (lhs: AttendanceType, rhs: AttendanceType) -> Bool { lhs.sortOrder < rhs.sortOrder }
}

// MARK: - Uwagi / zachowanie

public struct Notice: Codable, Hashable, Identifiable, Sendable {
    public static let typeNeutral = 0
    public static let typePositive = 1
    public static let typeNegative = 2

    public var profileId: Int
    public var id: Int64
    public var type: Int
    public var semester: Int
    public var text: String
    public var category: String?
    public var points: Float?
    public var teacherId: Int64
    public var addedDate: Int64

    public init(profileId: Int, id: Int64, type: Int, semester: Int, text: String, category: String?, points: Float?,
                teacherId: Int64, addedDate: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        self.profileId = profileId
        self.id = id
        self.type = type
        self.semester = semester
        self.text = text
        self.category = category
        self.points = points
        self.teacherId = teacherId
        self.addedDate = addedDate
    }
}

public struct NoticeType: Codable, Hashable, Identifiable, Sendable {
    public var profileId: Int
    public var id: Int64
    public var name: String
    public init(profileId: Int, id: Int64, name: String) {
        self.profileId = profileId
        self.id = id
        self.name = name
    }
}

// MARK: - Ogłoszenia

public struct Announcement: Codable, Hashable, Identifiable, Sendable {
    public var profileId: Int
    public var id: Int64
    public var subject: String
    public var text: String?
    public var startDate: SDate?
    public var endDate: SDate?
    public var teacherId: Int64
    public var addedDate: Int64
    public var idString: String?

    public init(profileId: Int, id: Int64, subject: String, text: String?, startDate: SDate?, endDate: SDate?,
                teacherId: Int64, addedDate: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        self.profileId = profileId
        self.id = id
        self.subject = subject
        self.text = text
        self.startDate = startDate
        self.endDate = endDate
        self.teacherId = teacherId
        self.addedDate = addedDate
    }
}

// MARK: - Wiadomości

public struct Message: Codable, Hashable, Identifiable, Sendable {
    public static let typeReceived = 0
    public static let typeSent = 1
    public static let typeDeleted = 2
    public static let typeDraft = 3

    public var profileId: Int
    public var id: Int64
    public var type: Int
    public var subject: String
    /// Treść — `nil`, jeśli jeszcze nie została pobrana.
    public var body: String?
    /// Nadawca (dla wiadomości odebranych).
    public var senderId: Int64?
    public var addedDate: Int64

    public var isStarred: Bool = false
    /// Czy wiadomość ma załączniki (nawet jeśli nie są jeszcze znane).
    public var hasAttachmentsFlag: Bool = false
    public var attachmentIds: [Int64]?
    public var attachmentNames: [String]?
    public var attachmentSizes: [Int64]?

    public init(profileId: Int, id: Int64, type: Int, subject: String, body: String?, senderId: Int64?,
                addedDate: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        self.profileId = profileId
        self.id = id
        self.type = type
        self.subject = subject
        self.body = body
        self.senderId = senderId
        self.addedDate = addedDate
    }

    public var isReceived: Bool { type == Message.typeReceived }
    public var isSent: Bool { type == Message.typeSent }
    public var isDeleted: Bool { type == Message.typeDeleted }
    public var hasAttachments: Bool { hasAttachmentsFlag || !(attachmentIds ?? []).isEmpty }

    public mutating func addAttachment(id: Int64, name: String, size: Int64) {
        attachmentIds = (attachmentIds ?? []) + [id]
        attachmentNames = (attachmentNames ?? []) + [name]
        attachmentSizes = (attachmentSizes ?? []) + [size]
    }

    public mutating func clearAttachments() {
        attachmentIds = nil
        attachmentNames = nil
        attachmentSizes = nil
    }
}

public struct MessageRecipient: Codable, Hashable, Sendable {
    public var profileId: Int
    /// ID odbiorcy (nauczyciela) lub -1 dla „mnie”.
    public var id: Int64
    public var replyId: Int64
    /// -1 nieznane, 0 nieprzeczytana, 1 przeczytana (data nieznana), inaczej czas odczytu (ms).
    public var readDate: Int64
    public var messageId: Int64

    public init(profileId: Int, id: Int64, replyId: Int64 = -1, readDate: Int64 = -1, messageId: Int64) {
        self.profileId = profileId
        self.id = id
        self.replyId = replyId
        self.readDate = readDate
        self.messageId = messageId
    }
}

// MARK: - Szczęśliwy numerek

public struct LuckyNumber: Codable, Hashable, Identifiable, Sendable {
    public var profileId: Int
    public var date: SDate
    public var number: Int
    public var id: Int { date.value }

    public init(profileId: Int, date: SDate, number: Int) {
        self.profileId = profileId
        self.date = date
        self.number = number
    }
}

// MARK: - Nauczyciele, przedmioty, klasy

public struct Teacher: Codable, Hashable, Identifiable, Sendable {
    public static let typeTeacher = 0
    public static let typeEducator = 1
    public static let typePedagogue = 2
    public static let typeLibrarian = 3
    public static let typeSecretariat = 4
    public static let typePrincipal = 5
    public static let typeSchoolAdmin = 6
    public static let typeSpecialist = 7
    public static let typeSuperAdmin = 10
    public static let typeStudent = 12
    public static let typeParent = 14
    public static let typeParentsCouncil = 15
    public static let typeSchoolParentsCouncil = 16
    public static let typeOther = 24
    public static let isTeacherMask = 127

    public static let types = [typeTeacher, typeEducator, typePedagogue, typeLibrarian, typeSecretariat, typePrincipal,
                               typeSchoolAdmin, typeSpecialist, typeSuperAdmin, typeStudent, typeParent,
                               typeParentsCouncil, typeSchoolParentsCouncil, typeOther]

    public var profileId: Int
    public var id: Int64
    public var loginId: String?
    public var name: String?
    public var surname: String?
    /// Maska bitowa typów (`1 << type`).
    public var type: Int = 0
    public var typeDescription: String?
    public var subjects: [Int64] = []

    public init(profileId: Int, id: Int64, name: String?, surname: String?, loginId: String? = nil) {
        self.profileId = profileId
        self.id = id
        self.name = name
        self.surname = surname
        self.loginId = loginId
    }

    public func isType(_ t: Int) -> Bool { type & (1 << t) != 0 }
    public var isTeacher: Bool { type <= Teacher.isTeacherMask }
    public mutating func setTeacherType(_ t: Int) { type |= (1 << t) }
    public mutating func unsetTeacherType(_ t: Int) { type &= ~(1 << t) }
    public mutating func addSubject(_ id: Int64) { if !subjects.contains(id) { subjects.append(id) } }

    public var fullName: String { "\(name ?? "") \(surname ?? "")".fixName() }
    public var fullNameLastFirst: String { "\(surname ?? "") \(name ?? "")".fixName() }
    public var initials: String { fullName.nameInitials() }
    public var shortName: String {
        let first = (name ?? "").first.map { String($0) } ?? ""
        return "\(first).\(surname ?? "")"
    }

    public static func typeName(_ type: Int, description: String? = nil) -> String {
        let suffix = description.map { " (\($0))" } ?? ""
        switch type {
        case typeTeacher: return "Nauczyciel"
        case typeParentsCouncil: return "Rada rodziców" + suffix
        case typeSchoolParentsCouncil: return "Szkolna rada rodziców"
        case typePedagogue: return "Pedagog"
        case typeLibrarian: return "Bibliotekarz"
        case typeSchoolAdmin: return "Administrator szkoły"
        case typeSuperAdmin: return "Superadministrator"
        case typeSecretariat: return "Sekretariat"
        case typePrincipal: return "Dyrektor"
        case typeEducator: return "Wychowawca" + suffix
        case typeParent: return "Rodzic" + suffix
        case typeStudent: return "Uczeń" + suffix
        case typeSpecialist: return "Specjalista"
        default: return "Inny" + suffix
        }
    }

    public var typeText: String {
        Teacher.types.filter { isType($0) }.map { Teacher.typeName($0, description: typeDescription) }.joined(separator: ", ")
    }
}

public struct Subject: Codable, Hashable, Identifiable, Sendable {
    public var profileId: Int
    public var id: Int64
    public var longName: String
    public var shortName: String
    public var color: Int

    public init(profileId: Int, id: Int64, longName: String, shortName: String, color: Int? = nil) {
        self.profileId = profileId
        self.id = id
        self.longName = longName
        self.shortName = shortName
        self.color = color ?? Colors.fromName(longName)
    }
}

public struct Team: Codable, Hashable, Identifiable, Sendable {
    public static let typeClass = 1
    public static let typeVirtual = 2

    public var profileId: Int
    public var id: Int64
    public var name: String
    public var type: Int
    public var code: String?
    public var teacherId: Int64

    public init(profileId: Int, id: Int64, name: String, type: Int, code: String?, teacherId: Int64) {
        self.profileId = profileId
        self.id = id
        self.name = name
        self.type = type
        self.code = code
        self.teacherId = teacherId
    }
}

public struct Classroom: Codable, Hashable, Identifiable, Sendable {
    public var profileId: Int
    public var id: Int64
    public var name: String
    public init(profileId: Int, id: Int64, name: String) {
        self.profileId = profileId
        self.id = id
        self.name = name
    }
}

public struct LessonRange: Codable, Hashable, Sendable {
    public var profileId: Int
    public var lessonNumber: Int
    public var startTime: STime
    public var endTime: STime
    public init(profileId: Int, lessonNumber: Int, startTime: STime, endTime: STime) {
        self.profileId = profileId
        self.lessonNumber = lessonNumber
        self.startTime = startTime
        self.endTime = endTime
    }
}

public struct GradeCategory: Codable, Hashable, Sendable {
    public static let typeNormal = 0
    public static let typeNormalComment = 1
    public static let typeBehaviour = 2
    public static let typeBehaviourComment = 3
    public static let typeDescriptive = 4
    public static let typeText = 5
    public static let typePoint = 6

    public var profileId: Int
    public var categoryId: Int64
    public var weight: Float
    public var color: Int
    public var text: String?
    public var columns: [String] = []
    public var valueFrom: Float = 0
    public var valueTo: Float = 0
    public var type: Int = GradeCategory.typeNormal

    public init(profileId: Int, categoryId: Int64, weight: Float, color: Int, text: String?, type: Int = GradeCategory.typeNormal) {
        self.profileId = profileId
        self.categoryId = categoryId
        self.weight = weight
        self.color = color
        self.text = text
        self.type = type
    }

    public func withValueRange(from: Float, to: Float) -> GradeCategory {
        var c = self
        c.valueFrom = from
        c.valueTo = to
        return c
    }

    public var key: String { "\(type):\(categoryId)" }
}

// MARK: - Nieobecności nauczycieli

public struct TeacherAbsence: Codable, Hashable, Identifiable, Sendable {
    public var profileId: Int
    public var id: Int64
    public var type: Int64
    public var name: String?
    public var dateFrom: SDate
    public var dateTo: SDate
    public var timeFrom: STime?
    public var timeTo: STime?
    public var teacherId: Int64
    public var addedDate: Int64

    public init(profileId: Int, id: Int64, type: Int64, name: String?, dateFrom: SDate, dateTo: SDate,
                timeFrom: STime?, timeTo: STime?, teacherId: Int64,
                addedDate: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        self.profileId = profileId
        self.id = id
        self.type = type
        self.name = name
        self.dateFrom = dateFrom
        self.dateTo = dateTo
        self.timeFrom = timeFrom
        self.timeTo = timeTo
        self.teacherId = teacherId
        self.addedDate = addedDate
    }
}

public struct TeacherAbsenceType: Codable, Hashable, Identifiable, Sendable {
    public var profileId: Int
    public var id: Int64
    public var name: String
    public init(profileId: Int, id: Int64, name: String) {
        self.profileId = profileId
        self.id = id
        self.name = name
    }
}

// MARK: - Metadane i liczniki synchronizacji

public struct Metadata: Codable, Hashable, Sendable {
    public var profileId: Int
    public var thingType: MetadataType
    public var thingId: Int64
    public var seen: Bool
    public var notified: Bool

    public init(profileId: Int, thingType: MetadataType, thingId: Int64, seen: Bool, notified: Bool) {
        self.profileId = profileId
        self.thingType = thingType
        self.thingId = thingId
        self.seen = seen
        self.notified = notified
    }

    public var key: String { Metadata.key(thingType, thingId) }
    public static func key(_ type: MetadataType, _ id: Int64) -> String { "\(type.rawValue):\(id)" }
}

public let SYNC_NEVER: Int64 = 0
public let SYNC_ALWAYS: Int64 = 1

public struct EndpointTimer: Codable, Hashable, Sendable {
    public var profileId: Int
    public var endpointId: Int
    /// Ostatnia synchronizacja (ms).
    public var lastSync: Int64?
    /// Następna synchronizacja (ms) lub `SYNC_ALWAYS` / `SYNC_NEVER`.
    public var nextSync: Int64 = SYNC_ALWAYS
    /// Wymuś synchronizację tylko z daną funkcją.
    public var featureType: FeatureType?

    public init(profileId: Int, endpointId: Int, lastSync: Int64? = nil, nextSync: Int64 = SYNC_ALWAYS, featureType: FeatureType? = nil) {
        self.profileId = profileId
        self.endpointId = endpointId
        self.lastSync = lastSync
        self.nextSync = nextSync
        self.featureType = featureType
    }
}

/// Notatka użytkownika przypięta do elementu (lekcji, oceny, wydarzenia…).
public struct Note: Codable, Hashable, Identifiable, Sendable {
    public var profileId: Int
    public var id: Int64
    public var ownerType: String?
    public var ownerId: Int64?
    public var topic: String?
    public var body: String
    public var color: Int?
    public var addedDate: Int64

    public init(profileId: Int, id: Int64, ownerType: String?, ownerId: Int64?, topic: String?, body: String, color: Int? = nil,
                addedDate: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        self.profileId = profileId
        self.id = id
        self.ownerType = ownerType
        self.ownerId = ownerId
        self.topic = topic
        self.body = body
        self.color = color
        self.addedDate = addedDate
    }
}
