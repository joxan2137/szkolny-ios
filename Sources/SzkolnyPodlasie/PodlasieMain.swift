//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kacper Ziubryniewicz i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Przetwarzanie zrzutu danych ucznia (`/pobierzDaneUcznia`) — odpowiednik klas `PodlasieApiMain`,
// `PodlasieApiLuckyNumber`, `PodlasieApiTeachers`, `PodlasieApiTimetable`, `PodlasieApiGrades`,
// `PodlasieApiFinalGrades`, `PodlasieApiEvents` i `PodlasieApiHomework` z aplikacji na Androida.
//

import Foundation
import SzkolnyKit

enum PodlasieMain {
    static let tag = "PodlasieApiMain"

    /// Przetwarza całą odpowiedź endpointu głównego.
    static func process(_ data: SyncData, json: JSON, today: SDate = .today) {
        // Zapisz zespół klasy, jeśli jeszcze nie istnieje.
        data.getTeam(id: nil, name: data.podlasieClassName ?? "", schoolCode: data.podlasieSchoolShortName ?? "", isTeamClass: true)

        if let number = json.getInt("LuckyNumber") {
            processLuckyNumber(data, number: number, today: today)
        }
        if let rows = json.getJsonArray("Teacher") {
            processTeachers(data, rows: rows.filter(\.isObject))
        }
        if let rows = json.getJsonArray("Timetable") {
            processTimetable(data, rows: rows.filter(\.isObject), today: today)
        }
        if let rows = json.getJsonArray("Marks") {
            processGrades(data, rows: rows.filter(\.isObject))
        }
        if let rows = json.getJsonArray("MarkFinal") {
            processFinalGrades(data, rows: rows.filter(\.isObject))
        }
        if let rows = json.getJsonArray("News") {
            processEvents(data, rows: rows.filter(\.isObject))
        }
        if let rows = json.getJsonArray("Tasks") {
            processHomework(data, rows: rows.filter(\.isObject), today: today)
        }

        data.setSyncNext(PodlasieConst.endpointMain, syncIn: SYNC_ALWAYS)
    }

    // MARK: Szczęśliwy numerek

    static func processLuckyNumber(_ data: SyncData, number: Int, today: SDate) {
        let lucky = LuckyNumber(profileId: data.profileId, date: today, number: number)
        data.luckyNumbers.append(lucky)
        data.addMetadata(.luckyNumber, Int64(lucky.date.value), seen: true)
    }

    // MARK: Nauczyciele

    static func processTeachers(_ data: SyncData, rows: [JSON]) {
        for row in rows {
            guard let id = row.getLong("ExternalId"),
                  let firstName = row.getString("FirstName"),
                  let lastName = row.getString("LastName") else { continue }
            let isEducator = row.getInt("Educator") == 1

            data.teachers[id] = Teacher(profileId: data.profileId, id: id, name: firstName, surname: lastName, loginId: nil)

            if isEducator, let teamClass = data.teamClass {
                data.teams[teamClass.id]?.teacherId = id
            }
        }
    }

    // MARK: Plan lekcji

    /// Tydzień do pobrania: argument `weekStart` lub bieżący tydzień (od soboty — następny).
    static func weekRange(_ data: SyncData, today: SDate) -> (SDate, SDate) {
        var currentWeekStart = today.weekStart
        if today.weekDay > 4 {
            currentWeekStart = currentWeekStart.adding(days: 7)
        }
        let weekStart = data.arguments?.getString("weekStart").flatMap { SDate.fromYmd($0) } ?? currentWeekStart
        return (weekStart, weekStart.adding(days: 6))
    }

    static func processTimetable(_ data: SyncData, rows: [JSON], today: SDate) {
        let (weekStart, weekEnd) = weekRange(data, today: today)
        // Przy pierwszej synchronizacji zapisywany jest cały plan z odpowiedzi.
        let isProfileEmpty = data.profile?.empty == true

        var days = Set<SDate>()
        var startDate: SDate?
        var endDate: SDate?

        for row in rows {
            guard let date = SDate.fromYmd(row.getString("Date")) else { continue }
            if (date > weekEnd || date < weekStart) && !isProfileEmpty { continue }
            startDate = min(startDate ?? date, date)
            endDate = max(endDate ?? date, date)
            days.insert(date)

            guard let lessonNumber = row.getInt("LessonNumber"),
                  let startTime = STime.fromHms(row.getString("TimeFrom")),
                  let endTime = STime.fromHms(row.getString("TimeTo")),
                  let subjectName = row.getString("SchoolSubject") else { continue }
            let subject = data.getSubject(id: nil, name: subjectName)

            guard let teacherFirstName = row.getString("TeacherFirstName"),
                  let teacherLastName = row.getString("TeacherLastName") else { continue }
            let teacher = data.getTeacher(firstName: teacherFirstName, lastName: teacherLastName)

            guard let group = row.getString("Group") else { continue }
            let team = data.getTeam(id: nil, name: group, schoolCode: data.podlasieSchoolShortName ?? "",
                                    isTeamClass: group == "cała klasa")

            var lesson = Lesson(profileId: data.profileId, id: -1)
            lesson.type = Lesson.typeNormal
            lesson.date = date
            lesson.lessonNumber = lessonNumber
            lesson.startTime = startTime
            lesson.endTime = endTime
            lesson.subjectId = subject.id
            lesson.teacherId = teacher.id
            lesson.teamId = team.id
            lesson.classroom = row.getString("Room")
            lesson.id = lesson.buildId()
            lesson.ownerId = lesson.buildOwnerId()
            data.lessons.append(lesson)
        }

        if var date = startDate, var end = endDate {
            if weekEnd > end { end = weekEnd }
            while date <= end {
                if !days.contains(date) {
                    var noLessons = Lesson(profileId: data.profileId, id: Int64(date.value))
                    noLessons.type = Lesson.typeNoLessons
                    noLessons.date = date
                    data.lessons.append(noLessons)
                }
                date = date.adding(days: 1)
            }
        }

        data.toRemove.append(.timetableBetween(weekStart, weekEnd))
    }

    // MARK: Oceny

    static func processGrades(_ data: SyncData, rows: [JSON]) {
        for row in rows {
            guard let id = row.getLong("ExternalId"), let name = row.getString("Mark") else { continue }
            let value = GradesManager.value(of: name)
            let weight = row.getFloat("Weight") ?? 0
            let includeToAverage = row.getInt("IncludeToAverage") != 0
            let color = row.getString("Color").flatMap { Colors.fromCss($0) } ?? -1
            let category = row.getString("Category") ?? ""
            let comment = row.getString("Comment") ?? ""
            let semester = row.getString("TermShortcut")?.count ?? data.podlasieCurrentSemester

            guard let teacherFirstName = row.getString("TeacherFirstName"),
                  let teacherLastName = row.getString("TeacherLastName") else { continue }
            let teacher = data.getTeacher(firstName: teacherFirstName, lastName: teacherLastName)

            guard let subjectName = row.getString("SchoolSubject") else { continue }
            let subject = data.getSubject(id: nil, name: subjectName)

            let addedDate = SDate.fromYmd(row.getString("ReceivedDate"))?.millis ?? currentTimeMillis()

            let grade = Grade(profileId: data.profileId, id: id, name: name, type: Grade.typeNormal, value: value,
                              weight: includeToAverage ? weight : 0, color: color, category: category,
                              description: nil, comment: comment, semester: semester, teacherId: teacher.id,
                              subjectId: subject.id, addedDate: addedDate)
            data.grades.append(grade)
            data.addMetadata(.grade, id)
        }

        data.toRemove.append(.gradesAllWithType(Grade.typeNormal))
    }

    static func processFinalGrades(_ data: SyncData, rows: [JSON]) {
        guard let profile = data.profile else { return }
        for row in rows {
            guard let id = row.getLong("ExternalId"), let mark = row.getString("Mark") else { continue }
            let proposedMark = row.getString("ProposedMark") ?? "0"
            let name = GradesManager.numberName(of: mark)
            let value = GradesManager.value(of: name)
            guard let semester = row.getString("TermShortcut")?.count,
                  let typeName = row.getString("Type") else { continue }

            let type: Int
            let proposedType: Int
            switch typeName {
            case "S":
                type = semester == 1 ? Grade.typeSemester1Final : Grade.typeSemester2Final
                proposedType = semester == 1 ? Grade.typeSemester1Proposed : Grade.typeSemester2Proposed
            case "Y", "R":
                type = Grade.typeYearFinal
                proposedType = Grade.typeYearProposed
            default:
                continue
            }

            guard let subjectName = row.getString("SchoolSubject") else { continue }
            let subject = data.getSubject(id: nil, name: subjectName)

            let semesterStart = semester == 1 ? profile.dateSemester1Start : profile.dateSemester2Start
            let addedDate = profile.empty ? semesterStart.millis : currentTimeMillis()

            let grade = Grade(profileId: data.profileId, id: id, name: name, type: type, value: value, weight: 0,
                              color: -1, category: nil, description: nil, comment: nil, semester: semester,
                              teacherId: -1, subjectId: subject.id, addedDate: addedDate)
            data.grades.append(grade)
            data.addMetadata(.grade, id, seen: profile.empty, notified: profile.empty)

            if proposedMark != "0" {
                let proposedName = GradesManager.numberName(of: proposedMark)
                let proposed = Grade(profileId: data.profileId, id: -id, name: proposedName, type: proposedType,
                                     value: GradesManager.value(of: proposedName), weight: 0, color: -1,
                                     category: nil, description: nil, comment: nil, semester: semester,
                                     teacherId: -1, subjectId: subject.id, addedDate: addedDate)
                data.grades.append(proposed)
                data.addMetadata(.grade, proposed.id, seen: profile.empty, notified: profile.empty)
            }
        }

        for type in [Grade.typeSemester1Final, Grade.typeSemester1Proposed, Grade.typeSemester2Final,
                     Grade.typeSemester2Proposed, Grade.typeYearFinal, Grade.typeYearProposed] {
            data.toRemove.append(.gradesAllWithType(type))
        }
    }

    // MARK: Wydarzenia (aktualności)

    static func processEvents(_ data: SyncData, rows: [JSON]) {
        for row in rows {
            guard let id = row.getLong("ExternalId"),
                  let dateFrom = row.getString("DateFrom"),
                  let date = SDate.fromYmd(dateFrom) else { continue }
            // Android: `Time.fromY_m_d_H_m_s` zwraca 00:00:00, gdy nie ma godziny.
            let time = PodlasieData.timeFromDateTime(dateFrom) ?? STime(0, 0, 0)

            let name = (row.getString("Name") ?? "").replacingOccurrences(of: "&#34;", with: "\"")
            let description = (row.getString("Description") ?? "").replacingOccurrences(of: "&#34;", with: "\"")

            let type: Int64
            switch row.getString("Category")?.lowercased() {
            case "klasówka": type = Event.typeExam
            case "praca domowa": type = Event.typeHomework
            case "wycieczka": type = Event.typeExcursion
            default: type = Event.typeDefault
            }

            guard let teacherFirstName = row.getString("PersonEnteringDataFirstName"),
                  let teacherLastName = row.getString("PersonEnteringDataLastName") else { continue }
            let teacher = data.getTeacher(firstName: teacherFirstName, lastName: teacherLastName)

            let lesson = lessonAt(data, date: date, time: time)

            let addedDate = row.getString("CreateDate").flatMap { SDate.isoToMillis($0) } ?? currentTimeMillis()

            var event = Event(profileId: data.profileId, id: id, date: date, time: time, topic: name, color: nil,
                              type: type, teacherId: teacher.id, subjectId: lesson?.subjectId ?? -1,
                              teamId: data.teamClass?.id ?? -1, addedDate: addedDate)
            event.homeworkBody = description
            event.isDownloaded = true

            data.events.append(event)
            data.addMetadata(type == Event.typeHomework ? .homework : .event, id)
        }

        data.toRemove.append(.eventsFuture)
    }

    /// Lekcja rozpoczynająca się o danej godzinie (z tej synchronizacji lub zapisana wcześniej).
    static func lessonAt(_ data: SyncData, date: SDate, time: STime) -> Lesson? {
        let matches: (Lesson) -> Bool = {
            $0.type != Lesson.typeNoLessons && $0.displayDate == date && $0.startTime == time
        }
        return data.lessons.first(where: matches) ?? data.existing?.lessons.first(where: matches)
    }

    // MARK: Zadania domowe

    static func processHomework(_ data: SyncData, rows: [JSON], today: SDate) {
        for row in rows.reversed() {
            guard let id = row.getString("ExternalId")?.crc32 else { continue }
            let topic = (row.getString("Title") ?? "").replacingOccurrences(of: "&#34;", with: "\"")
            let description = (row.getString("Message") ?? "").replacingOccurrences(of: "&#34;", with: "\"")

            var event = Event(profileId: data.profileId, id: id, date: today, time: nil, topic: topic, color: nil,
                              type: Event.typeHomework, teacherId: -1, subjectId: -1,
                              teamId: data.teamClass?.id ?? -1, addedDate: currentTimeMillis())
            event.homeworkBody = description
            event.isDownloaded = true

            event.attachmentIds = []
            event.attachmentNames = []
            if let attachments = row.getString("Attachments") {
                for part in attachments.split(separator: ",") {
                    let url = part.trimmingCharacters(in: .whitespaces)
                    guard let filename = url.firstMatch("&filename=(.*?)&")?[safe: 1],
                          let ext = url.firstMatch("&ext=(.*?)&")?[safe: 1] else { continue }
                    // Nazwa zawiera adres pliku: „nazwa.ext:https://…” (jak na Androidzie).
                    event.addAttachment(id: url.crc32, name: "\(filename).\(ext):\(url)")
                }
            }

            data.events.append(event)
            data.addMetadata(.homework, id)
        }

        data.toRemove.append(.eventsFutureWithType(Event.typeHomework))
    }
}

// MARK: - Pierwsze logowanie

enum PodlasieFirstLogin {
    static let tag = "PodlasieFirstLogin"

    /// Tworzy profil ucznia z odpowiedzi `/pobierzDaneUcznia`.
    static func buildProfile(_ data: SyncData, json: JSON) -> Profile {
        let uuid = json.getString("Uuid")
        let login = json.getString("Login")
        let firstName = json.getString("FirstName") ?? ""
        let lastName = json.getString("LastName") ?? ""
        let studentNameLong = "\(firstName) \(lastName)".fixName()
        let studentNameShort = PodlasieData.shortName(studentNameLong)
        let schoolName = json.getString("SchoolName")
        let className = json.getString("SchoolClass")
        let schoolYear = json.getString("ActualSchoolYear")?.replacingOccurrences(of: " ", with: "/")
        let semester = json.getString("ActualTermShortcut")?.count
        let apiUrl = json.getString("URL")

        var profile = Profile(id: data.loginStore.id, loginStoreId: data.loginStore.id, loginStoreType: .podlasie,
                              name: studentNameLong, subname: login, studentNameLong: studentNameLong,
                              studentNameShort: studentNameShort, accountName: nil)
        profile.putStudentData("studentId", uuid)
        profile.putStudentData("studentLogin", login)
        profile.putStudentData("schoolName", schoolName)
        profile.putStudentData("className", className)
        profile.putStudentData("schoolYear", schoolYear)
        profile.putStudentData("currentSemester", semester ?? 1)
        profile.putStudentData("apiUrl", apiUrl)

        if let yearStart = schoolYear?.split(separator: "/").first.flatMap({ Int($0) }) {
            if yearStart != profile.studentSchoolYearStart {
                profile.dateSemester1Start = SDate(yearStart, 9, 1)
                profile.dateSemester2Start = SDate(yearStart + 1, 2, 1)
                profile.dateYearEnd = SDate(yearStart + 1, 6, 30)
            }
            profile.studentSchoolYearStart = yearStart
        }
        profile.studentClassName = className
        profile.userCode = PodlasieData.userCode(login: login, studentId: uuid)
        return profile
    }
}
