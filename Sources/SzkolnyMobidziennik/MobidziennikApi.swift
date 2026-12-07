//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Mobidziennik — „API”: zrzut bazy (`/api/zrzutbazy`), czyli tekst z tabelami rozdzielonymi `T@B#LA`,
// wierszami `\n` i kolumnami `|` (odpowiednik `data/api/MobidziennikApi*.kt`).
//

import Foundation
import SzkolnyKit

extension MobidziennikData {
    private static let apiTag = "MobidziennikApi"

    /// Endpoint `ENDPOINT_MOBIDZIENNIK_API_MAIN`.
    func syncApiMain() async throws {
        let text = try await webGet(Self.apiTag, "/api/zrzutbazy")
        try parseApi(text)
        data.setSyncNext(MobidziennikEndpoint.apiMain, syncIn: SYNC_ALWAYS)
    }

    /// Dzieli zrzut na tabele (i wiersze).
    static func splitTables(_ text: String) -> [[String]] {
        text.components(separatedBy: MobidziennikConst.tableSeparator).map { table in
            table.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
        }
    }

    func parseApi(_ text: String) throws {
        guard text.contains(MobidziennikConst.tableSeparator) else {
            throw ApiError(.mobidziennikWebInvalidResponse, message: "MobiDziennik: błąd odpowiedzi serwera.",
                           response: text, tag: Self.apiTag)
        }
        let tables = Self.splitTables(text)
        for (index, rows) in tables.enumerated() {
            switch index {
            case 0: parseUsers(rows)
            case 3: parseDates(rows)
            case 4: parseSubjects(rows)
            case 7: parseTeams(rows)
            case 9: parseTeamRelations(rows)
            case 14: parseGradeCategories(rows)
            // 15 (lekcje) i 16 (frekwencja) — na Androidzie frekwencja z API jest wyłączona (używana jest strona WWW)
            case 17: parseNotices(rows)
            case 18: parseGrades(rows)
            case 21: parseEvents(rows)
            case 23: parseHomework(rows)
            case 24: parseTimetable(rows)
            default: break
            }
        }
    }

    // MARK: Tabela 0 — użytkownicy (nauczyciele: kolumna 1 == "*")

    func parseUsers(_ rows: [String]) {
        for row in rows where !row.isEmpty {
            let cols = MobiParse.columns(row)
            guard cols.col(1) == "*", let id = Int64(cols.col(0)) else { continue }
            let name = cols.col(4).fixName()
            let surname = cols.col(5).fixName()
            // zachowaj dane z listy odbiorców (loginId, typ)
            var teacher = data.teachers[id] ?? Teacher(profileId: profileId, id: id, name: name, surname: surname)
            teacher.name = name
            teacher.surname = surname
            data.teachers[id] = teacher
        }
    }

    // MARK: Tabela 3 — daty (semestry)

    func parseDates(_ rows: [String]) {
        for row in rows where !row.isEmpty {
            let cols = MobiParse.columns(row)
            guard let date = MobiParse.date(cols.col(3)) else { continue }
            switch cols.col(1) {
            case "semestr1_poczatek":
                data.profile?.dateSemester1Start = date
                data.profile?.studentSchoolYearStart = date.year
            case "semestr2_poczatek": data.profile?.dateSemester2Start = date
            case "koniec_roku_szkolnego": data.profile?.dateYearEnd = date
            default: break
            }
        }
    }

    // MARK: Tabela 4 — przedmioty

    func parseSubjects(_ rows: [String]) {
        for row in rows where !row.isEmpty {
            let cols = MobiParse.columns(row)
            guard let id = Int64(cols.col(0)) else { continue }
            let longName = cols.col(1).trimmingCharacters(in: .whitespaces)
            let shortName = cols.col(2).trimmingCharacters(in: .whitespaces)
            var subject = Subject(profileId: profileId, id: id, longName: longName, shortName: shortName)
            if let old = data.subjects[id] { subject.color = old.color }
            data.subjects[id] = subject
        }
    }

    // MARK: Tabele 7 i 9 — zespoły i przynależność ucznia

    func parseTeams(_ rows: [String]) {
        for row in rows where !row.isEmpty {
            let cols = MobiParse.columns(row)
            guard let id = Int64(cols.col(0)) else { continue }
            let name = cols.col(1) + cols.col(2)
            let type = Int(cols.col(3)) ?? Team.typeVirtual
            let teacherId = Int64(cols.col(4)) ?? -1
            data.teams[id] = Team(profileId: profileId, id: id, name: name, type: type,
                                  code: "\(serverName ?? ""):\(name)", teacherId: teacherId)
        }
    }

    func parseTeamRelations(_ rows: [String]) {
        for row in rows where !row.isEmpty {
            let cols = MobiParse.columns(row)
            guard Int(cols.col(1)) == studentId, let teamId = Int64(cols.col(2)) else { continue }
            let studentNumber = Int(cols.col(4)) ?? -1
            guard let team = data.teams[teamId] else { continue }
            if team.type == Team.typeClass {
                data.profile?.studentNumber = studentNumber
                data.profile?.studentClassName = team.name
                classTeamId = team.id
            }
        }
    }

    // MARK: Tabela 14 — kategorie ocen

    func parseGradeCategories(_ rows: [String]) {
        for row in rows where !row.isEmpty {
            let cols = MobiParse.columns(row)
            guard let teamId = Int64(cols.col(1)), data.teams[teamId] != nil,
                  let id = Int64(cols.col(0)) else { continue }
            let weight = Float(cols.col(3)) ?? 0
            let color = Colors.fromCss("#" + cols.col(6)) ?? -1
            var category = GradeCategory(profileId: profileId, categoryId: id, weight: weight, color: color,
                                         text: cols.col(4))
            category.columns = cols.col(7).components(separatedBy: ";")
            data.addGradeCategory(category)
        }
    }

    // MARK: Tabela 17 — uwagi

    func parseNotices(_ rows: [String]) {
        for row in rows where !row.isEmpty {
            let cols = MobiParse.columns(row)
            // Android przerywa przy pierwszym wierszu innego ucznia — tutaj pomijamy tylko ten wiersz
            guard Int(cols.col(2)) == studentId, let id = Int64(cols.col(0)) else { continue }
            let type: Int
            switch cols.col(3) {
            case "0": type = Notice.typeNegative
            case "1": type = Notice.typePositive
            default: type = Notice.typeNeutral
            }
            let notice = Notice(profileId: profileId, id: id, type: type, semester: Int(cols.col(6)) ?? 1,
                                text: cols.col(4), category: nil, points: nil,
                                teacherId: Int64(cols.col(5)) ?? -1,
                                addedDate: (MobiParse.date(cols.col(7)) ?? SDate(2019, 1, 1)).millis)
            data.notices.append(notice)
            data.addMetadata(.notice, id, seen: profileEmpty, notified: profileEmpty)
        }
    }

    // MARK: Tabela 18 — oceny

    func parseGrades(_ rows: [String]) {
        guard let profile = data.profile else { return }
        let existing = Dictionary((data.existing?.grades ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var addedDate = currentTimeMillis()
        for row in rows where !row.isEmpty {
            let cols = MobiParse.columns(row)
            guard Int(cols.col(1)) == studentId, let id = Int64(cols.col(0)) else { continue }
            let categoryId = Int64(cols.col(6)) ?? -1
            let categoryColumn = Int(cols.col(10)) ?? 1
            let name = cols.col(7)
            let value = Float(cols.col(11)) ?? 0
            let semester = Int(cols.col(5)) ?? 1
            let teacherId = Int64(cols.col(2)) ?? -1
            let subjectId = Int64(cols.col(3)) ?? -1
            let type: Int
            switch cols.col(8) {
            case "3": type = semester == 1 ? Grade.typeSemester1Proposed : Grade.typeSemester2Proposed
            case "1": type = semester == 1 ? Grade.typeSemester1Final : Grade.typeSemester2Final
            case "4": type = Grade.typeYearProposed
            case "2": type = Grade.typeYearFinal
            default: type = Grade.typeNormal
            }

            var weight: Float = 0
            var category = ""
            var description = ""
            var color = -1
            if let c = data.gradeCategory(categoryId, type: GradeCategory.typeNormal) {
                weight = c.weight
                category = c.text ?? ""
                description = c.columns[safe: categoryColumn - 1] ?? ""
                color = c.color
            }
            // oceny „0” nie są liczone do średniej
            if value == 0 { weight = 0 }

            var grade = Grade(profileId: profileId, id: id, name: name, type: type, value: value, weight: weight,
                              color: color, category: category, description: description, comment: nil,
                              semester: semester, teacherId: teacherId, subjectId: subjectId, addedDate: addedDate)
            // szczegóły z WWW (średnia klasy, data dodania, kolor) zapisane przy wcześniejszych synchronizacjach
            // — na Androidzie `gradeDao().getDetails()` / `updateDetails()`
            if let old = existing[id] {
                grade.addedDate = old.addedDate
                grade.classAverage = old.classAverage
                grade.color = old.color
            }

            if profile.empty {
                addedDate = profile.dateSemester1Start.millis
            }
            data.grades.append(grade)
            data.addMetadata(.grade, id, seen: profileEmpty, notified: profileEmpty)
            addedDate += 1
        }
        let semester = profile.currentSemester
        for type in [Grade.typeNormal, Grade.typeSemester1Final, Grade.typeSemester2Final, Grade.typeSemester1Proposed,
                     Grade.typeSemester2Proposed, Grade.typeYearFinal, Grade.typeYearProposed] {
            data.toRemove.append(.gradesSemesterWithType(semester, type))
        }
    }

    // MARK: Tabela 21 — wydarzenia (sprawdziany, kartkówki)

    func parseEvents(_ rows: [String]) {
        for row in rows where !row.isEmpty {
            let cols = MobiParse.columns(row)
            guard let teamId = Int64(cols.col(2)), data.teams[teamId] != nil, let id = Int64(cols.col(0)),
                  let date = MobiParse.date(cols.col(4)) else { continue }
            var type = Event.typeDefault
            var topic = cols.col(5).trimmingCharacters(in: .whitespacesAndNewlines)
            if let match = topic.firstMatch(MobiRegex.eventType) {
                let typeText = match[1]
                switch typeText {
                case "sprawdzian": type = Event.typeExam
                case "kartkówka": type = Event.typeShortQuiz
                default: break
                }
                topic = topic.replacingOccurrences(of: "(\(typeText))", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let event = Event(profileId: profileId, id: id, date: date, time: MobiParse.time(cols.col(6)), topic: topic,
                              color: nil, type: type, teacherId: Int64(cols.col(1)) ?? -1,
                              subjectId: Int64(cols.col(3)) ?? -1, teamId: teamId,
                              addedDate: MobiParse.dateTimeMillis(cols.col(7)) ?? currentTimeMillis())
            data.events.append(event)
            data.addMetadata(.event, id, seen: profileEmpty, notified: profileEmpty)
        }
        data.toRemove.append(.eventsFutureWithType(Event.typeDefault))
        data.toRemove.append(.eventsFutureWithType(Event.typeExam))
        data.toRemove.append(.eventsFutureWithType(Event.typeShortQuiz))
    }

    // MARK: Tabela 23 — zadania domowe

    func parseHomework(_ rows: [String]) {
        for row in rows where !row.isEmpty {
            let cols = MobiParse.columns(row)
            guard let teamId = Int64(cols.col(5)), data.teams[teamId] != nil, let id = Int64(cols.col(0)),
                  let date = MobiParse.date(cols.col(2)) else { continue }
            let topic = cols.col(1).htmlToPlainText.trimmingCharacters(in: .whitespacesAndNewlines)
            let event = Event(profileId: profileId, id: id, date: date, time: MobiParse.time(cols.col(3)), topic: topic,
                              color: nil, type: Event.typeHomework, teacherId: Int64(cols.col(7)) ?? -1,
                              subjectId: Int64(cols.col(6)) ?? -1, teamId: teamId)
            data.events.append(event)
            data.addMetadata(.homework, id, seen: profileEmpty, notified: profileEmpty)
        }
        data.toRemove.append(.eventsFutureWithType(Event.typeHomework))
    }

    // MARK: Tabela 24 — plan lekcji (od dziś do końca przyszłego tygodnia)

    func parseTimetable(_ rows: [String], today: SDate = .today) {
        guard let profile = data.profile else { return }
        let lessonsRows = rows.filter { !$0.isEmpty }.map(MobiParse.columns)

        let dataStart = today
        let dataEnd = today.adding(days: 7 + (6 - today.weekDay))
        data.toRemove.append(.timetableBetween(dataStart, dataEnd, isExtra: false))

        var dataDays: [SDate] = []
        var d = dataStart
        while d <= dataEnd {
            dataDays.append(d)
            d = d.adding(days: 1)
        }

        // początek lekcji (HHMMSS) → koniec lekcji
        var lessonRanges: [Int: STime] = [:]
        var lessons: [Lesson] = []

        for cols in lessonsRows {
            guard let date = MobiParse.date(cols.col(2)) else { continue }
            let startTime = MobiParse.time(cols.col(3))
            let endTime = MobiParse.time(cols.col(4))
            let startValue = startTime.value
            lessonRanges[startValue] = endTime
            dataDays.removeAll { $0 == date }

            let subjectId = subjectId(longName: cols.col(5).trimmingCharacters(in: .whitespaces))
            let teacherName = (cols.col(7) + " " + cols.col(6)).fixName()
            let teacherId = data.teachers.values.singleOrNil { $0.fullNameLastFirst == teacherName }?.id
            let teamName = cols.col(8) + cols.col(9)
            let teamId = data.teams.values.singleOrNil { $0.name == teamName }?.id
            let classroom = cols.col(11).notEmptyOrNil

            var lesson = Lesson(profileId: profileId, id: -1)
            switch cols.col(1) {
            case "plan_lekcji", "lekcja", "zastepstwo":
                lesson.type = cols.col(1) == "zastepstwo" ? Lesson.typeChange : Lesson.typeNormal
                lesson.date = date
                lesson.lessonNumber = startValue
                lesson.startTime = startTime
                lesson.endTime = endTime
                lesson.subjectId = subjectId
                lesson.teacherId = teacherId
                lesson.teamId = teamId
                lesson.classroom = classroom
            case "lekcja_odwolana":
                lesson.type = Lesson.typeCancelled
                lesson.oldDate = date
                lesson.oldLessonNumber = startValue
                lesson.oldStartTime = startTime
                lesson.oldEndTime = endTime
                lesson.oldSubjectId = subjectId
                lesson.oldTeamId = teamId
            default:
                continue
            }
            lesson.id = lesson.buildId()
            lesson.ownerId = lesson.buildOwnerId()

            if lesson.type != Lesson.typeNormal {
                let seen = profile.empty || date < today
                data.addMetadata(.lessonChange, lesson.id, seen: seen, notified: seen)
            }
            lessons.append(lesson)
        }

        // numery lekcji: kolejne godziny rozpoczęcia
        for (index, start) in lessonRanges.keys.sorted().enumerated() {
            for i in lessons.indices {
                if lessons[i].lessonNumber == start { lessons[i].lessonNumber = index + 1 }
                if lessons[i].oldLessonNumber == start { lessons[i].oldLessonNumber = index + 1 }
            }
            if let end = lessonRanges[start] {
                data.lessonRanges[index + 1] = LessonRange(profileId: profileId, lessonNumber: index + 1,
                                                           startTime: STime(value: start), endTime: end)
            }
        }
        data.lessons.append(contentsOf: lessons)

        for day in dataDays {
            var lesson = Lesson(profileId: profileId, id: Int64(day.value))
            lesson.type = Lesson.typeNoLessons
            lesson.date = day
            data.lessons.append(lesson)
        }
    }
}
