//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Konto demonstracyjne — generuje przykładowe dane bez łączenia się z żadnym serwerem.
//

import Foundation

public final class DemoEdziennik: Edziennik {
    public init() {}

    public static let loginType: LoginType = .demo
    public static let loginModes: [LoginModeInfo] = [
        LoginModeInfo(mode: .demo, name: "Konto demonstracyjne",
                      description: "Przykładowe dane — pozwala wypróbować aplikację bez konta w e-dzienniku.",
                      fields: [])
    ]

    public func firstLogin(_ data: SyncData) async throws {
        var profile = Profile(id: data.loginStore.id, loginStoreId: data.loginStore.id, loginStoreType: .demo,
                              name: "Jan Szkolny", subname: "Konto demonstracyjne",
                              studentNameLong: "Jan Szkolny", studentNameShort: "Jan S.", accountName: nil)
        profile.studentClassName = "2A"
        profile.studentNumber = 7
        profile.syncEnabled = true
        profile.registration = Profile.registrationDisabled
        profile.userCode = "demo:1234"
        data.firstLoginProfiles = [profile]
    }

    private struct DemoSubject {
        let id: Int64
        let name: String
        let short: String
        let teacher: Int64
    }

    private let teacherNames: [(Int64, String, String)] = [
        (1, "Anna", "Nowak"), (2, "Piotr", "Wiśniewski"), (3, "Katarzyna", "Wójcik"), (4, "Tomasz", "Kamiński"),
        (5, "Magdalena", "Lewandowska"), (6, "Marek", "Zieliński"), (7, "Agnieszka", "Szymańska"), (8, "Paweł", "Woźniak"),
    ]

    private let subjectList: [DemoSubject] = [
        DemoSubject(id: 101, name: "Język polski", short: "pol", teacher: 1),
        DemoSubject(id: 102, name: "Matematyka", short: "mat", teacher: 2),
        DemoSubject(id: 103, name: "Język angielski", short: "ang", teacher: 3),
        DemoSubject(id: 104, name: "Historia", short: "his", teacher: 4),
        DemoSubject(id: 105, name: "Biologia", short: "bio", teacher: 5),
        DemoSubject(id: 106, name: "Fizyka", short: "fiz", teacher: 6),
        DemoSubject(id: 107, name: "Chemia", short: "chem", teacher: 5),
        DemoSubject(id: 108, name: "Informatyka", short: "inf", teacher: 6),
        DemoSubject(id: 109, name: "Wychowanie fizyczne", short: "wf", teacher: 8),
        DemoSubject(id: 110, name: "Geografia", short: "geo", teacher: 7),
    ]

    public func sync(_ data: SyncData, features: Set<FeatureType>) async throws {
        guard let profile = data.profile else { throw ApiError(.profileMissing) }
        let pid = profile.id
        let today = SDate.today
        var rng = SeededRandom(seed: UInt64(today.weekStart.value))

        data.progress(0.1, "Generowanie danych demonstracyjnych…")

        // Nauczyciele, przedmioty, klasa
        for (id, n, s) in teacherNames {
            var t = Teacher(profileId: pid, id: id, name: n, surname: s)
            t.setTeacherType(Teacher.typeTeacher)
            if id == 2 { t.setTeacherType(Teacher.typeEducator) }
            data.teachers[id] = t
        }
        for s in subjectList {
            data.subjects[s.id] = Subject(profileId: pid, id: s.id, longName: s.name, shortName: s.short)
            data.teachers[s.teacher]?.addSubject(s.id)
        }
        data.teams[1] = Team(profileId: pid, id: 1, name: "2A", type: Team.typeClass, code: "demo:2A", teacherId: 2)

        // Godziny lekcji
        let starts = [(8, 0), (8, 55), (9, 50), (10, 55), (11, 50), (12, 45), (13, 40), (14, 35)]
        for (i, s) in starts.enumerated() {
            let st = STime(s.0, s.1)
            data.lessonRanges[i + 1] = LessonRange(profileId: pid, lessonNumber: i + 1, startTime: st, endTime: st.adding(minutes: 45))
        }

        // Plan lekcji: bieżący i następny tydzień
        let plan: [[Int64]] = [
            [101, 102, 103, 104, 109, 109],
            [102, 105, 106, 101, 110, 103],
            [108, 108, 101, 102, 107],
            [103, 104, 102, 105, 106, 101, 110],
            [101, 102, 109, 103, 104],
        ]
        for weekOffset in [0, 7] {
            let weekStart = today.weekStart.adding(days: weekOffset)
            for day in 0..<7 {
                let date = weekStart.adding(days: day)
                guard day < 5 else {
                    var nl = Lesson(profileId: pid, id: Int64(date.value))
                    nl.type = Lesson.typeNoLessons
                    nl.date = date
                    data.lessons.append(nl)
                    continue
                }
                for (i, subjectId) in plan[day].enumerated() {
                    let subj = subjectList.first { $0.id == subjectId }!
                    let range = data.lessonRanges[i + 1]!
                    var l = Lesson(profileId: pid, id: -1)
                    l.date = date
                    l.lessonNumber = i + 1
                    l.startTime = range.startTime
                    l.endTime = range.endTime
                    l.subjectId = subjectId
                    l.teacherId = subj.teacher
                    l.teamId = 1
                    l.classroom = "\(10 + Int(subjectId % 20))"
                    // przykładowe zmiany: odwołana lekcja i zastępstwo
                    if day == 2 && i == 4 && weekOffset == 0 {
                        l.type = Lesson.typeCancelled
                        l.oldDate = date; l.oldLessonNumber = i + 1; l.oldStartTime = range.startTime; l.oldEndTime = range.endTime
                        l.oldSubjectId = subjectId; l.oldTeacherId = subj.teacher; l.oldTeamId = 1; l.oldClassroom = l.classroom
                        l.date = nil; l.startTime = nil; l.endTime = nil; l.subjectId = nil; l.teacherId = nil; l.classroom = nil
                    } else if day == 3 && i == 2 && weekOffset == 0 {
                        l.type = Lesson.typeChange
                        l.oldDate = date; l.oldLessonNumber = i + 1; l.oldStartTime = range.startTime; l.oldEndTime = range.endTime
                        l.oldSubjectId = subjectId; l.oldTeacherId = subj.teacher; l.oldTeamId = 1; l.oldClassroom = l.classroom
                        l.teacherId = 7
                    }
                    l.id = l.buildId()
                    l.ownerId = l.buildOwnerId()
                    if l.type != Lesson.typeNormal {
                        data.addMetadata(.lessonChange, l.id, seen: false, notified: profile.empty)
                    }
                    data.lessons.append(l)
                }
            }
            data.toRemove.append(.timetableBetween(weekStart, weekStart.adding(days: 6)))
        }

        data.progress(0.4, "Oceny…")

        // Oceny
        let gradeNames = ["5", "4+", "3", "5-", "6", "4", "2+", "3+", "4-", "5", "1", "np"]
        let categories: [(String, Float, Int)] = [("Sprawdzian", 3, Colors.argb(0xf44336)), ("Kartkówka", 2, Colors.argb(0x2196f3)),
                                                   ("Odpowiedź ustna", 1, Colors.argb(0x4caf50)), ("Praca domowa", 1, Colors.argb(0x795548)),
                                                   ("Aktywność", 1, Colors.argb(0xff9800))]
        var gradeId: Int64 = 1000
        for s in subjectList {
            let count = 4 + Int(rng.next() % 5)
            for i in 0..<count {
                let name = gradeNames[Int(rng.next() % UInt64(gradeNames.count))]
                let cat = categories[Int(rng.next() % UInt64(categories.count))]
                let semester = i < count / 2 ? 1 : profile.currentSemester
                let addedDaysAgo = Int(rng.next() % 60)
                let g = Grade(profileId: pid, id: gradeId, name: name, type: Grade.typeNormal,
                              value: GradesManager.value(of: name), weight: name == "np" ? 0 : cat.1, color: cat.2,
                              category: cat.0, description: "\(cat.0) — \(s.name.lowercased())", comment: nil,
                              semester: semester, teacherId: s.teacher, subjectId: s.id,
                              addedDate: today.adding(days: -addedDaysAgo).millis + 8 * 3600_000)
                data.grades.append(g)
                data.addMetadata(.grade, g.id, seen: addedDaysAgo > 3, notified: profile.empty)
                gradeId += 1
            }
            if profile.currentSemester == 2 {
                let fin = Grade(profileId: pid, id: gradeId, name: "4", type: Grade.typeSemester1Final, value: 4, weight: 0,
                                color: Colors.argb(0x9e9e9e), category: "Ocena semestralna", description: nil, comment: nil,
                                semester: 1, teacherId: s.teacher, subjectId: s.id)
                data.grades.append(fin)
                gradeId += 1
            }
        }
        data.toRemove.append(.gradesAll)

        data.progress(0.6, "Terminarz…")

        // Wydarzenia i zadania domowe
        let eventsDef: [(Int, Int64, Int64, String)] = [
            (1, Event.typeHomework, 102, "Zadania 1–5 ze strony 87"),
            (2, Event.typeShortQuiz, 103, "Kartkówka ze słówek (unit 4)"),
            (3, Event.typeExam, 104, "Sprawdzian: II wojna światowa"),
            (5, Event.typeHomework, 101, "Wypracowanie: charakterystyka bohatera"),
            (6, Event.typeProject, 108, "Projekt: strona internetowa klasy"),
            (8, Event.typeExam, 102, "Sprawdzian: funkcja kwadratowa"),
            (9, Event.typeExcursion, 110, "Wycieczka do planetarium"),
            (12, Event.typePtMeeting, -1, "Zebranie z rodzicami"),
            (-2, Event.typeHomework, 105, "Notatka o fotosyntezie"),
        ]
        for (i, e) in eventsDef.enumerated() {
            var date = today.adding(days: e.0)
            while date.isWeekend { date = date.adding(days: 1) }
            let subj = subjectList.first { $0.id == e.2 }
            var ev = Event(profileId: pid, id: Int64(5000 + i), date: date, time: e.1 == Event.typePtMeeting ? STime(17, 0) : nil,
                           topic: e.3, color: nil, type: e.1, teacherId: subj?.teacher ?? 2, subjectId: e.2, teamId: 1,
                           addedDate: today.adding(days: -1).millis)
            if e.1 == Event.typeHomework {
                ev.homeworkBody = "\(e.3).\n\nProszę przynieść zeszyt na następną lekcję."
            }
            data.events.append(ev)
            data.addMetadata(e.1 == Event.typeHomework ? .homework : .event, ev.id, seen: i > 2, notified: profile.empty)
        }
        data.toRemove.append(.eventsFuture)

        data.progress(0.7, "Frekwencja…")

        // Frekwencja z ostatnich 4 tygodni
        var attId: Int64 = 9000
        for d in 1...28 {
            let date = today.adding(days: -d)
            guard !date.isWeekend else { continue }
            let dayPlan = plan[date.weekDay]
            for (i, subjectId) in dayPlan.enumerated() {
                let r = rng.next() % 40
                let base: Int
                let name: String
                let sym: String
                switch r {
                case 0: base = Attendance.typeAbsent; name = "nieobecność"; sym = "nb"
                case 1: base = Attendance.typeAbsentExcused; name = "nieobecność usprawiedliwiona"; sym = "u"
                case 2: base = Attendance.typeBelated; name = "spóźnienie"; sym = "sp"
                case 3: base = Attendance.typeReleased; name = "zwolnienie"; sym = "zw"
                default: base = Attendance.typePresent; name = "obecność"; sym = "ob"
                }
                let subj = subjectList.first { $0.id == subjectId }!
                var a = Attendance(profileId: pid, id: attId, baseType: base, typeName: name, typeShort: sym, typeSymbol: sym,
                                   typeColor: nil, date: date, startTime: data.lessonRanges[i + 1]?.startTime,
                                   semester: profile.semester(for: date), teacherId: subj.teacher, subjectId: subjectId,
                                   addedDate: date.millis + 15 * 3600_000)
                a.lessonNumber = i + 1
                a.lessonTopic = "Temat lekcji \(i + 1)"
                data.attendances.append(a)
                data.addMetadata(.attendance, a.id, seen: true, notified: true)
                attId += 1
            }
        }

        // Uwagi
        data.notices = [
            Notice(profileId: pid, id: 1, type: Notice.typePositive, semester: profile.currentSemester,
                   text: "Wzorowe przygotowanie do konkursu matematycznego.", category: "Pochwała", points: 10, teacherId: 2,
                   addedDate: today.adding(days: -10).millis),
            Notice(profileId: pid, id: 2, type: Notice.typeNegative, semester: profile.currentSemester,
                   text: "Brak stroju na lekcji wychowania fizycznego.", category: "Uwaga", points: -5, teacherId: 8,
                   addedDate: today.adding(days: -4).millis),
        ]
        for n in data.notices { data.addMetadata(.notice, n.id, seen: true, notified: true) }

        // Ogłoszenia
        let ann = Announcement(profileId: pid, id: 1, subject: "Dzień otwarty szkoły",
                               text: "Zapraszamy wszystkich uczniów i rodziców na dzień otwarty, który odbędzie się w najbliższą sobotę.",
                               startDate: today.adding(days: -2), endDate: today.adding(days: 5), teacherId: 2)
        data.announcements.append(ann)
        data.addMetadata(.announcement, ann.id, seen: false, notified: profile.empty)

        // Szczęśliwy numerek
        let ln = LuckyNumber(profileId: pid, date: today, number: 1 + Int(rng.next() % 30))
        data.luckyNumbers.append(ln)
        data.addMetadata(.luckyNumber, Int64(today.value), seen: false, notified: profile.empty)

        // Wiadomości
        if data.existing?.messages.isEmpty ?? true {
            let msgs: [(Int64, Int, String, Int64?, Int)] = [
                (1, Message.typeReceived, "Wycieczka klasowa — zgody", 2, 1),
                (2, Message.typeReceived, "Poprawa sprawdzianu", 6, 3),
                (3, Message.typeSent, "Pytanie o zadanie domowe", nil, 5),
            ]
            for m in msgs {
                var msg = Message(profileId: pid, id: m.0, type: m.1, subject: m.2, body: nil, senderId: m.3,
                                  addedDate: today.adding(days: -m.4).millis + 10 * 3600_000)
                msg.hasAttachmentsFlag = m.0 == 1
                data.messages.append(msg)
                if m.1 == Message.typeSent {
                    data.messageRecipients.append(MessageRecipient(profileId: pid, id: 3, messageId: m.0))
                } else {
                    data.messageRecipients.append(MessageRecipient(profileId: pid, id: -1, readDate: m.0 == 1 ? 0 : 1, messageId: m.0))
                }
                data.addMetadata(.message, m.0, seen: m.0 != 1, notified: profile.empty)
            }
        }

        data.progress(1.0, "Gotowe")
    }

    public func getMessage(_ data: SyncData, message: Message) async throws {
        var m = message
        switch message.id {
        case 1:
            m.body = "Dzień dobry,\n\nproszę o dostarczenie podpisanych zgód na wycieczkę do końca tygodnia.\n\nPozdrawiam,\nPiotr Wiśniewski"
            m.clearAttachments()
            m.addAttachment(id: 1, name: "zgoda_wycieczka.pdf", size: 48_213)
        case 2:
            m.body = "Poprawa sprawdzianu z fizyki odbędzie się w czwartek na 7. lekcji."
        default:
            m.body = "Dzień dobry, czy zadanie z historii jest na jutro?\nJan"
        }
        data.messages.append(m)
        if message.isReceived {
            data.messageRecipients.append(MessageRecipient(profileId: data.profileId, id: -1, readDate: currentTimeMillis(), messageId: m.id))
        }
    }

    public func sendMessage(_ data: SyncData, recipients: [Teacher], subject: String, text: String) async throws {
        let id = currentTimeMillis()
        let m = Message(profileId: data.profileId, id: id, type: Message.typeSent, subject: subject, body: text, senderId: nil)
        data.messages.append(m)
        for r in recipients {
            data.messageRecipients.append(MessageRecipient(profileId: data.profileId, id: r.id, messageId: id))
        }
        data.addMetadata(.message, id, seen: true, notified: true)
    }

    public func getRecipientList(_ data: SyncData) async throws {}

    public func getAttachment(_ data: SyncData, owner: AttachmentOwner, attachmentId: Int64, attachmentName: String) async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(attachmentName.replacingOccurrences(of: ".pdf", with: ".txt"))
        try Data("To jest przykładowy załącznik z konta demonstracyjnego.".utf8).write(to: url)
        data.downloadedFile = url
    }
}

/// Prosty deterministyczny generator liczb pseudolosowych (xorshift).
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
