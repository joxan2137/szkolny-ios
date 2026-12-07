//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Endpointy USOS API — odpowiedniki klas `UsosApiUser`, `UsosApiTerms`, `UsosApiCourses`,
// `UsosApiTimetable`, `UsosApiEctsPoints` i `UsosApiExamReports` z aplikacji na Androida.
// Każdy endpoint składa się z części sieciowej (`run…`) i czystego przetwarzania odpowiedzi (`process`).
//

import Foundation
import SzkolnyKit

// MARK: - Funkcje i endpointy

enum UsosFeatures {
    /// Funkcje → endpointy (jak `UsosFeatures` na Androidzie).
    static let features: [(FeatureType, [Int])] = [
        (.studentInfo, [UsosConst.endpointUser]),
        (.schoolInfo, [UsosConst.endpointTerms]),
        (.teamInfo, [UsosConst.endpointCourses]),
        (.timetable, [UsosConst.endpointTimetable]),
        (.grades, [UsosConst.endpointEctsPoints, UsosConst.endpointExamReports]),
    ]

    /// Endpointy do pobrania (posortowane po ID), z uwzględnieniem liczników synchronizacji.
    static func endpoints(for requested: Set<FeatureType>, data: SyncData) -> [Int] {
        let syncFeatures = (requested.isEmpty ? FeatureType.unnecessary : requested).union(FeatureType.necessary)
        var ids = Set<Int>()
        for (feature, endpoints) in features where syncFeatures.contains(feature) {
            for id in endpoints where data.shouldSync(id) { ids.insert(id) }
        }
        return ids.sorted()
    }

    static func progressText(_ endpointId: Int) -> String {
        switch endpointId {
        case UsosConst.endpointUser: return "Pobieranie danych studenta…"
        case UsosConst.endpointTerms: return "Pobieranie informacji o uczelni…"
        case UsosConst.endpointCourses: return "Pobieranie listy zajęć…"
        case UsosConst.endpointTimetable: return "Pobieranie planu zajęć…"
        case UsosConst.endpointEctsPoints: return "Pobieranie punktów ECTS…"
        case UsosConst.endpointExamReports: return "Pobieranie ocen…"
        default: return "Synchronizacja…"
        }
    }

    static func tag(_ endpointId: Int) -> String {
        switch endpointId {
        case UsosConst.endpointUser: return UsosUser.tag
        case UsosConst.endpointTerms: return UsosTerms.tag
        case UsosConst.endpointCourses: return UsosCourses.tag
        case UsosConst.endpointTimetable: return UsosTimetable.tag
        case UsosConst.endpointEctsPoints: return UsosEctsPoints.tag
        case UsosConst.endpointExamReports: return UsosExamReports.tag
        default: return "Usos"
        }
    }

    static func run(_ endpointId: Int, data: SyncData, api: UsosApi) async throws {
        switch endpointId {
        case UsosConst.endpointUser: try await UsosUser.run(data, api: api)
        case UsosConst.endpointTerms: try await UsosTerms.run(data, api: api)
        case UsosConst.endpointCourses: try await UsosCourses.run(data, api: api)
        case UsosConst.endpointTimetable: try await UsosTimetable.run(data, api: api)
        case UsosConst.endpointEctsPoints: try await UsosEctsPoints.run(data, api: api)
        case UsosConst.endpointExamReports: try await UsosExamReports.run(data, api: api)
        default: break
        }
    }

    static func incomplete(_ tag: String, _ json: JSON? = nil) -> ApiError {
        ApiError(.usosApiIncompleteResponse, message: "Brakujące dane w odpowiedzi serwera USOS.",
                 response: json?.serializedString(), tag: tag)
    }
}

/// Identyfikatory prowadzących z listy obiektów użytkowników (dodaje nauczycieli).
private func lecturerIds(_ data: SyncData, _ json: JSON, _ key: String) -> [Int64] {
    (json.getJsonArray(key) ?? []).compactMap { lecturer in
        guard let id = lecturer.getLong("id"),
              let firstName = lecturer.getString("first_name"),
              let lastName = lecturer.getString("last_name") else { return nil }
        return data.getTeacher(firstName: firstName, lastName: lastName, id: id).id
    }
}

// MARK: - Pierwsze logowanie

enum UsosFirstLogin {
    static let tag = "UsosFirstLogin"

    static func buildProfile(_ data: SyncData, json: JSON) throws -> Profile {
        guard let programmes = json.getJsonArray("student_programmes"), !programmes.isEmpty else {
            throw ApiError(.usosNoStudentProgrammes, message: "Student nie jest zapisany na żaden kierunek.",
                           response: json.serializedString(), tag: tag)
        }
        let studentName = "\(json.getString("first_name") ?? "") \(json.getString("last_name") ?? "")".fixName()

        var profile = Profile(id: data.loginStore.id, loginStoreId: data.loginStore.id, loginStoreType: .usos,
                              name: studentName, subname: data.usosSchoolId, studentNameLong: studentName,
                              studentNameShort: UsosData.shortName(studentName), accountName: nil,
                              studentData: ["studentId": JSON(json.getInt("id"))])
        profile.studentNumber = UsosData.studentNumber(json.getString("student_number")) ?? -1
        profile.studentClassName = programmes[0].getJsonObject("programme")?.getString("id")
        profile.userCode = "\(data.usosSchoolId ?? "null"):\(profile.studentNumber)"
        return profile
    }
}

// MARK: - Dane studenta (7000)

enum UsosUser {
    static let tag = "UsosApiUser"

    static func run(_ data: SyncData, api: UsosApi) async throws {
        let json = try await api.requestJSON("users/user", params: [("fields", UsosFields.user)], tag: tag)
        try process(data, json: json)
        data.setSyncNext(UsosConst.endpointUser, syncIn: 4 * UsosConst.day)
    }

    static func process(_ data: SyncData, json: JSON) throws {
        guard let programmes = json.getJsonArray("student_programmes"), !programmes.isEmpty else {
            throw ApiError(.usosNoStudentProgrammes, message: "Student nie jest zapisany na żaden kierunek.",
                           response: json.serializedString(), tag: tag)
        }
        let studentName = "\(json.getString("first_name") ?? "") \(json.getString("last_name") ?? "")".fixName()
        let studentProgrammeId = programmes[0].getString("id")
        let programmeId = programmes[0].getJsonObject("programme")?.getString("id")

        data.usosStudentId = json.getInt("id") ?? data.usosStudentId
        data.profile?.studentNameLong = studentName
        data.profile?.studentNameShort = UsosData.shortName(studentName)
        data.profile?.studentNumber = UsosData.studentNumber(json.getString("student_number")) ?? -1
        data.profile?.studentClassName = programmeId

        if let programmeId {
            var team = data.getTeam(id: nil, name: programmeId, schoolCode: data.usosSchoolId ?? "", isTeamClass: true)
            team.code = "\(data.usosSchoolId ?? "null"):\(studentProgrammeId ?? "null"):\(programmeId)"
            data.teams[team.id] = team
        }
        // Najpierw do zmiennej: `profile?.x = …` otwiera dostęp modyfikujący do `profile`
        // jeszcze przed obliczeniem prawej strony, a getter też czyta `profile` (exclusivity).
        let userCode = data.usosUserCode
        data.profile?.userCode = userCode
    }
}

// MARK: - Cykle dydaktyczne (7010)

enum UsosTerms {
    static let tag = "UsosApiTerms"

    /// Bez `names` — wyszukuje cykle z bieżącego roku; z `names` — pobiera podane cykle (brakujące nazwy).
    static func run(_ data: SyncData, api: UsosApi, names: Set<String>? = nil, today: SDate = .today) async throws {
        let terms: [JSON]
        if let names {
            let json = try await api.requestJSON("terms/terms", params: [("term_ids", names.sorted().joined(separator: "|"))], tag: tag)
            guard let object = json.objectValue else { throw UsosFeatures.incomplete(tag, json) }
            terms = object.keys.sorted().compactMap { object[$0] }.filter(\.isObject)
        } else {
            let json = try await api.requestJSON("terms/search", params: [("query", String(today.year))], tag: tag)
            guard let array = json.arrayValue else { throw UsosFeatures.incomplete(tag, json) }
            terms = array.filter(\.isObject)
        }
        guard process(data, terms: terms, today: today) else { throw UsosFeatures.incomplete(tag) }
        data.setSyncNext(UsosConst.endpointTerms, syncIn: 2 * UsosConst.day)
    }

    /// Zapisuje nazwy cykli i ustawia daty semestrów na podstawie aktywnego cyklu.
    static func process(_ data: SyncData, terms: [JSON], today: SDate) -> Bool {
        guard var profile = data.profile else { return false }
        var termNames = data.usosTermNames
        for term in terms {
            let id = term.getString("id")
            let name = UsosData.langString(term, "name")
            let orderKey = term.getString("order_key") ?? "null"
            if let id, let name {
                termNames[id] = "\(orderKey)$\(name)"
            }

            guard term.getBoolean("is_active") ?? false,
                  let startDate = SDate.fromYmd(term.getString("start_date")),
                  let finishDate = SDate.fromYmd(term.getString("finish_date")),
                  startDate <= today && today <= finishDate else { continue }

            if startDate.month >= 8 {
                profile.dateSemester1Start = startDate
            } else {
                profile.dateSemester2Start = startDate
            }
            if finishDate.month >= 8 {
                profile.dateYearEnd = finishDate
            } else {
                // koniec semestru zimowego = początek letniego (jak na Androidzie)
                profile.dateSemester2Start = finishDate
            }
        }
        profile.studentSchoolYearStart = profile.dateSemester1Start.year
        if profile.dateYearEnd <= profile.dateSemester1Start {
            let s1 = profile.dateSemester1Start
            profile.dateYearEnd = SDate(s1.year + 1, s1.month, s1.day)
        }
        data.profile = profile
        data.usosTermNames = termNames
        return true
    }
}

// MARK: - Zajęcia: zespoły i kategorie ocen (7020)

enum UsosCourses {
    static let tag = "UsosApiCourses"

    static func run(_ data: SyncData, api: UsosApi) async throws {
        let json = try await api.requestJSON("courses/user", params: [
            ("active_terms_only", "false"),
            ("fields", UsosFields.courses),
        ], tag: tag)
        guard process(data, json: json) else { throw UsosFeatures.incomplete(tag, json) }
        data.setSyncNext(UsosConst.endpointCourses, syncIn: 2 * UsosConst.day)
    }

    /// Każda grupa zajęciowa → zespół (ID = `course_unit_id`) i kategoria ocen (tekst = ID przedmiotu,
    /// kolumna = rodzaj zajęć, waga = punkty ECTS).
    static func process(_ data: SyncData, json: JSON) -> Bool {
        guard let editionsByTerm = json.getJsonObject("course_editions")?.objectValue else { return false }
        let courseEditions = editionsByTerm.keys.sorted()
            .flatMap { editionsByTerm[$0]?.arrayValue ?? [] }
            .filter(\.isObject)

        var hasValidTeam = false
        for courseEdition in courseEditions {
            guard let courseId = courseEdition.getString("course_id"),
                  let courseName = UsosData.langString(courseEdition, "course_name"),
                  let userGroups = courseEdition.getJsonArray("user_groups") else { continue }
            for userGroup in userGroups where userGroup.isObject {
                guard let courseUnitId = userGroup.getLong("course_unit_id"),
                      let groupNumber = userGroup.getInt("group_number"),
                      let classType = UsosData.langString(userGroup, "class_type"),
                      let classTypeId = userGroup.getString("class_type_id"),
                      let termId = userGroup.getString("term_id") else { continue }
                let lecturers = lecturerIds(data, userGroup, "lecturers")

                let name = [data.profile?.studentClassName, "\(courseName) (\(classTypeId)\(groupNumber))"]
                    .compactMap { $0 }.joined(separator: " ")
                data.teams[courseUnitId] = Team(profileId: data.profileId, id: courseUnitId, name: name,
                                                type: Team.typeVirtual,
                                                code: "\(data.usosSchoolId ?? "null"):\(termId):\(courseId) \(classTypeId)\(groupNumber)",
                                                teacherId: lecturers.first ?? -1)

                let existing = data.gradeCategory(courseUnitId, type: GradeCategory.typeNormal)
                var category = GradeCategory(profileId: data.profileId, categoryId: courseUnitId,
                                             weight: existing?.weight ?? -1, color: 0, text: courseId)
                category.columns = [classType]
                data.addGradeCategory(category)

                hasValidTeam = true
            }
        }
        return hasValidTeam
    }
}

// MARK: - Plan zajęć (7030)

enum UsosTimetable {
    static let tag = "UsosApiTimetable"

    /// Tydzień do pobrania: argument `weekStart` lub bieżący tydzień (od soboty — następny).
    static func weekRange(_ data: SyncData, today: SDate) -> (SDate, SDate) {
        var currentWeekStart = today.weekStart
        if today.weekDay > 4 {
            currentWeekStart = currentWeekStart.adding(days: 7)
        }
        let weekStart = data.arguments?.getString("weekStart").flatMap { SDate.fromYmd($0) } ?? currentWeekStart
        return (weekStart, weekStart.adding(days: 6))
    }

    static func run(_ data: SyncData, api: UsosApi, today: SDate = .today) async throws {
        let (weekStart, weekEnd) = weekRange(data, today: today)
        let json = try await api.requestJSON("tt/user", params: [
            ("start", weekStart.stringYmd),
            ("days", "7"),
            ("fields", UsosFields.timetable),
        ], tag: tag)
        guard process(data, json: json, weekStart: weekStart, weekEnd: weekEnd) else { throw UsosFeatures.incomplete(tag, json) }
        data.toRemove.append(.timetableBetween(weekStart, weekEnd))
        data.setSyncNext(UsosConst.endpointTimetable, syncIn: SYNC_ALWAYS)
    }

    /// Kolor zajęć według rodzaju (wykład, ćwiczenia, laboratorium…).
    static func color(classTypeId: String?) -> Int {
        switch classTypeId {
        case "WYK": return Colors.argb(0x0d6091)
        case "CW": return Colors.argb(0x54306e)
        case "LAB": return Colors.argb(0x772747)
        case "KON": return Colors.argb(0x1e5128)
        case let id? where id.matches("^P?SEM"): return Colors.argb(0x1e5128)
        default: return Colors.argb(0x08534c)
        }
    }

    static func process(_ data: SyncData, json: JSON, weekStart: SDate, weekEnd: SDate) -> Bool {
        guard let activities = json.arrayValue else { return false }
        var foundDates = Set<SDate>()

        for activity in activities where activity.isObject {
            let type = activity.getString("type")
            guard type == "classgroup" || type == "classgroup2" else { continue }

            guard let startTime = activity.getString("start_time"),
                  let endTime = activity.getString("end_time") else { continue }
            let unitId = activity.getLong("unit_id") ?? -1
            guard let courseName = UsosData.langString(activity, "course_name"),
                  let courseId = activity.getString("course_id") else { continue }
            let lecturerIds = activity.getJsonArray("lecturer_ids")?.compactMap(\.int64Value)
            let buildingId = activity.getString("building_id")
            let roomNumber = activity.getString("room_number")
            let classTypeId = activity.getString("classtype_id")
            let groupNumber = activity.getString("group_number")

            var lesson = Lesson(profileId: data.profileId, id: -1)
            lesson.type = Lesson.typeNormal
            lesson.date = SDate.fromYmd(startTime)
            lesson.startTime = UsosData.timeFromDateTime(startTime) ?? STime(0, 0, 0)
            lesson.endTime = UsosData.timeFromDateTime(endTime) ?? STime(0, 0, 0)
            lesson.subjectId = data.getSubject(id: nil, name: courseName, shortName: courseId).id
            lesson.teacherId = lecturerIds?.first ?? -1
            lesson.teamId = unitId
            let place = [roomNumber.map { "Sala \($0)" }, buildingId.map { "bud. \($0)" }].compactMap { $0 }
                .joined(separator: " / ")
            let group = classTypeId.map { "(\($0)\(groupNumber ?? ""))" }
            lesson.classroom = [place.notEmptyOrNil, group].compactMap { $0 }.joined(separator: " ").notEmptyOrNil
            lesson.id = lesson.buildId()
            lesson.ownerId = lesson.buildOwnerId()
            lesson.color = color(classTypeId: classTypeId)

            if let date = lesson.date { foundDates.insert(date) }
            data.lessons.append(lesson)
        }

        var date = weekStart
        while date <= weekEnd {
            if !foundDates.contains(date) {
                var noLessons = Lesson(profileId: data.profileId, id: Int64(date.value))
                noLessons.type = Lesson.typeNoLessons
                noLessons.date = date
                data.lessons.append(noLessons)
            }
            date = date.adding(days: 1)
        }
        return true
    }
}

// MARK: - Punkty ECTS (7040)

enum UsosEctsPoints {
    static let tag = "UsosApiEctsPoints"

    static func run(_ data: SyncData, api: UsosApi) async throws {
        let json = try await api.requestJSON("courses/user_ects_points", tag: tag)
        guard process(data, json: json) else { throw UsosFeatures.incomplete(tag, json) }
        data.setSyncNext(UsosConst.endpointEctsPoints, syncIn: 2 * UsosConst.day)
    }

    /// `{termId: {courseId: "6.0"}}` → waga kategorii ocen danego przedmiotu.
    static func process(_ data: SyncData, json: JSON) -> Bool {
        guard let terms = json.objectValue else { return false }
        for termId in terms.keys.sorted() {
            guard let courses = terms[termId]?.objectValue else { continue }
            for (courseId, points) in courses {
                guard let text = points.stringValue else { continue }
                let weight = Float(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) ?? -1
                for (key, var category) in data.gradeCategories where category.text == courseId {
                    category.weight = weight
                    data.gradeCategories[key] = category
                }
            }
        }
        return true
    }
}

// MARK: - Protokoły egzaminacyjne / oceny (7050)

enum UsosExamReports {
    static let tag = "UsosApiExamReports"

    static let colorPassed = Int(Int32(bitPattern: 0xFF465FB3))
    static let colorFailed = Int(Int32(bitPattern: 0xFFB71C1C))
    static let colorNoGrade = Int(Int32(bitPattern: 0xFFBABABD))

    static func run(_ data: SyncData, api: UsosApi) async throws {
        let json = try await api.requestJSON("examrep/user2", params: [("fields", UsosFields.examReports)], tag: tag)
        guard let missingTermNames = process(data, json: json) else { throw UsosFeatures.incomplete(tag, json) }
        data.toRemove.append(.gradesAll)
        data.setSyncNext(UsosConst.endpointExamReports, syncIn: SYNC_ALWAYS)

        if !missingTermNames.isEmpty {
            try await UsosTerms.run(data, api: api, names: missingTermNames)
        }
    }

    /// `{termId: {courseId: [examReport]}}` → oceny. Zwraca ID cykli bez znanej nazwy (`nil` = zły format).
    static func process(_ data: SyncData, json: JSON) -> Set<String>? {
        guard let terms = json.objectValue else { return nil }
        let termNames = data.usosTermNames
        var missingTermNames = Set<String>()
        for termId in terms.keys.sorted() {
            guard let courses = terms[termId]?.objectValue else { continue }
            for courseId in courses.keys.sorted() {
                guard let examReports = courses[courseId]?.arrayValue else { continue }
                for examReport in examReports where examReport.isObject {
                    processExamReport(data, termId: termId, courseId: courseId, examReport: examReport,
                                      termNames: termNames, missingTermNames: &missingTermNames)
                }
            }
        }
        return missingTermNames
    }

    private static func processExamReport(_ data: SyncData, termId: String, courseId: String, examReport: JSON,
                                          termNames: [String: String], missingTermNames: inout Set<String>) {
        guard let examId = examReport.getString("id").flatMap({ Int64($0) }) else { return }
        let typeDescription = UsosData.langString(examReport, "type_description")
        guard let courseUnit = examReport.getJsonObject("course_unit"),
              let courseUnitId = courseUnit.getString("id").flatMap({ Int64($0) }),
              let courseName = UsosData.langString(courseUnit, "course_name"),
              let sessions = examReport.getJsonArray("sessions") else { return }

        let gradeCategory = data.gradeCategory(courseUnitId, type: GradeCategory.typeNormal)
        let classType = gradeCategory?.columns.first

        let subject = data.getSubject(id: nil, name: courseName, shortName: courseId)

        var hasGrade = false
        for session in sessions where session.isObject {
            guard let sessionNumber = session.getInt("number") else { continue }
            let sessionDescription = UsosData.langString(session, "description")
            guard let issuerGrade = session.getJsonObject("issuer_grades"),
                  let valueSymbol = issuerGrade.getString("value_symbol") else { continue }
            let passes = issuerGrade.getBoolean("passes")
            let countsIntoAverage = issuerGrade.getString("counts_into_average") ?? "T"
            let dateModified = issuerGrade.getString("date_modified")
            let modificationAuthorId = issuerGrade.getJsonObject("modification_author")?.getLong("id") ?? -1
            let comment = issuerGrade.getString("comment")

            // „3,5” i „3.5” — oba zapisy spotykane w USOS.
            let value = Float(valueSymbol.replacingOccurrences(of: ",", with: ".")) ?? 0

            if termNames[termId] == nil {
                missingTermNames.insert(termId)
            }

            // Waga = punkty ECTS przedmiotu (-1, gdy nieznane — wtedy 0, by nie psuć średniej).
            let ects = max(0, gradeCategory?.weight ?? 0)
            var grade = Grade(profileId: data.profileId, id: examId * 10 + Int64(sessionNumber), name: valueSymbol,
                              type: Grade.typeNormal, value: value, weight: countsIntoAverage == "T" ? ects : 0,
                              color: passes == true ? colorPassed : colorFailed, category: typeDescription,
                              description: [classType, sessionDescription, comment].compactMap { $0 }
                                  .joined(separator: " - ").notEmptyOrNil,
                              comment: termId, semester: 1, teacherId: modificationAuthorId, subjectId: subject.id,
                              addedDate: SDate.isoToMillis(dateModified) ?? currentTimeMillis())
            hasGrade = true

            if sessionNumber > 1 {
                // poprawa: poprzedni termin traci wagę i wskazuje na nową ocenę
                let originalId = examId * 10 + Int64(sessionNumber) - 1
                if let i = data.grades.firstIndex(where: { $0.id == originalId }) {
                    data.grades[i].parentId = grade.id
                    data.grades[i].weight = 0
                }
                grade.isImprovement = true
            }

            data.grades.append(grade)
            data.addMetadata(.grade, grade.id)
        }

        if !hasGrade {
            // „pusta” ocena — protokół bez wystawionej oceny
            let grade = Grade(profileId: data.profileId, id: examId * 10, name: "...", type: Grade.typeNoGrade,
                              value: 0, weight: 0, color: colorNoGrade, category: typeDescription,
                              description: classType, comment: termId, semester: 1, teacherId: -1,
                              subjectId: subject.id, addedDate: 0)
            data.grades.append(grade)
            data.addMetadata(.grade, grade.id, seen: true, notified: true)
        }
    }
}
