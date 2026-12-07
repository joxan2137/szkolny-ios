//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Endpointy API Librusa: dane ucznia, szkoły, klasy, nauczyciele, przedmioty, sale, lekcje, plan lekcji.
// Funkcje `parse…` przyjmują odpowiedź JSON i wypełniają `SyncData` (testowalne bez sieci).
//

import Foundation
import SzkolnyKit

extension LibrusContext {
    // MARK: Me

    /// `LibrusApiMe`
    func parseMe(_ json: JSON) {
        let me = json.getJsonObject("Me")
        let account = me?.getJsonObject("Account")
        let user = me?.getJsonObject("User")
        isPremium = account?.getBoolean("IsPremium") == true || account?.getBoolean("IsPremiumDemo") == true
        let isParent = account?.getInt("GroupId") == 5
        data.profile?.accountName = isParent
            ? LibrusUtil.fullName(account?.getString("FirstName"), account?.getString("LastName")) : nil
        data.profile?.studentNameLong = LibrusUtil.fullName(user?.getString("FirstName"), user?.getString("LastName"))
        data.setSyncNext(LibrusEndpoint.apiMe, syncIn: 2 * LibrusConst.day)
    }

    // MARK: Schools

    /// `LibrusApiSchools`
    func parseSchools(_ json: JSON) {
        let school = json.getJsonObject("School")
        let schoolId = school?.getInt("Id")
        let nameShort = school?.getString("Name").map { LibrusUtil.firstLetters($0) }
        let town = school?.getString("Town")?.lowercased()
        schoolName = "\(schoolId.map { String($0) } ?? "null")\(nameShort ?? "null")_\(town ?? "null")"

        if let ranges = school?.getJsonArray("LessonsRange") {
            data.lessonRanges.removeAll()
            for (index, range) in ranges.enumerated() {
                guard let from = STime.fromHm(range.getString("From")),
                      let to = STime.fromHm(range.getString("To")) else { continue }
                data.lessonRanges[index] = LessonRange(profileId: profileId, lessonNumber: index, startTime: from, endTime: to)
            }
        }
        data.setSyncNext(LibrusEndpoint.apiSchools, syncIn: 4 * LibrusConst.day)
    }

    // MARK: Classes

    /// `LibrusApiClasses`
    func parseClasses(_ json: JSON) {
        if let cls = json.getJsonObject("Class"), let id = cls.getLong("Id") {
            let name = "\(cls.getString("Number") ?? "null")\(cls.getString("Symbol") ?? "null")"
            let code = "\(schoolName ?? "null"):\(name)"
            let teacherId = cls.getJsonObject("ClassTutor")?.getLong("Id") ?? -1
            data.teams[id] = Team(profileId: profileId, id: id, name: name, type: Team.typeClass, code: code, teacherId: teacherId)
            data.profile?.studentClassName = name
            unitId = cls.getJsonObject("Unit")?.getLong("Id") ?? 0
            if let begin = SDate.fromYmd(cls.getString("BeginSchoolYear")) {
                data.profile?.dateSemester1Start = begin
                data.profile?.studentSchoolYearStart = begin.year
                if let sem2 = SDate.fromYmd(cls.getString("EndFirstSemester")) {
                    data.profile?.dateSemester2Start = sem2
                    if let end = SDate.fromYmd(cls.getString("EndSchoolYear")) {
                        data.profile?.dateYearEnd = end
                    }
                }
            }
        }
        data.setSyncNext(LibrusEndpoint.apiClasses, syncIn: 4 * LibrusConst.day)
    }

    // MARK: VirtualClasses

    /// `LibrusApiVirtualClasses`
    func parseVirtualClasses(_ json: JSON) {
        for vc in json.librusObjects("VirtualClasses") {
            guard let id = vc.getLong("Id") else { continue }
            let name = vc.getString("Name") ?? ""
            let teacherId = vc.getJsonObject("Teacher")?.getLong("Id") ?? -1
            data.teams[id] = Team(profileId: profileId, id: id, name: name, type: Team.typeVirtual,
                                  code: "\(schoolName ?? "null"):\(name)", teacherId: teacherId)
        }
        data.setSyncNext(LibrusEndpoint.apiVirtualClasses, syncIn: 4 * LibrusConst.day)
    }

    // MARK: Units

    /// `LibrusApiUnits`
    func parseUnits(_ json: JSON) {
        let unit = json.librusObjects("Units").singleOrNil { $0.getLong("Id") == unitId }
        if let unit {
            if let startPoints = unit.getJsonObject("BehaviourGradesSettings")?.getJsonObject("StartPoints") {
                startPointsSemester1 = startPoints.getInt("Semester1") ?? 0
                startPointsSemester2 = startPoints.getInt("Semester2") ?? startPointsSemester1
            }
            if let settings = unit.getJsonObject("GradesSettings") {
                enablePointGrades = settings.getBoolean("PointGradesEnabled") ?? true
                enableDescriptiveGrades = settings.getBoolean("DescriptiveGradesEnabled") ?? true
            }
        }
        data.setSyncNext(LibrusEndpoint.apiUnits, syncIn: 7 * LibrusConst.day)
    }

    // MARK: Users

    /// `LibrusApiUsers`
    func parseUsers(_ json: JSON) {
        for user in json.librusObjects("Users") {
            guard let id = user.getLong("Id") else { continue }
            let firstName = user.getString("FirstName")?.fixName() ?? ""
            let lastName = user.getString("LastName")?.fixName() ?? ""
            var teacher = Teacher(profileId: profileId, id: id, name: firstName, surname: lastName)
            // zachowaj identyfikator logowania (z listy odbiorców wiadomości)
            teacher.loginId = data.teachers[id]?.loginId
            if user.getBoolean("IsSchoolAdministrator") == true { teacher.setTeacherType(Teacher.typeSchoolAdmin) }
            if user.getBoolean("IsPedagogue") == true { teacher.setTeacherType(Teacher.typePedagogue) }
            data.teachers[id] = teacher
        }
        data.setSyncNext(LibrusEndpoint.apiUsers, syncIn: 4 * LibrusConst.day)
    }

    // MARK: Subjects

    /// `LibrusApiSubjects`
    func parseSubjects(_ json: JSON) {
        for subject in json.librusObjects("Subjects") {
            guard let id = subject.getLong("Id") else { continue }
            let longName = subject.getString("Name") ?? ""
            let shortName = subject.getString("Short") ?? ""
            data.subjects[id] = Subject(profileId: profileId, id: id, longName: longName, shortName: shortName,
                                        color: data.subjects[id]?.color)
        }
        data.subjects[1] = Subject(profileId: profileId, id: 1, longName: "Zachowanie", shortName: "zach",
                                   color: data.subjects[1]?.color)
        data.setSyncNext(LibrusEndpoint.apiSubjects, syncIn: 4 * LibrusConst.day)
    }

    // MARK: Classrooms

    /// Przyjazna nazwa sali (`LibrusApiClassrooms`).
    static func classroomName(name rawName: String?, symbol rawSymbol: String?) -> String {
        let name = rawName?.lowercased() ?? ""
        let symbol = rawSymbol?.lowercased() ?? ""
        // Kotlin: `split(" ").onEach { it[0] }.joinToString()` — części połączone ", "
        let nameShort = name.fixWhiteSpaces().components(separatedBy: " ").joined(separator: ", ")
        let symbolParts = symbol.fixWhiteSpaces().components(separatedBy: " ")
        let containsAll = symbolParts.allSatisfy { LibrusUtil.contains(name, $0) }
        if name != symbol && !LibrusUtil.contains(name, symbol) && !containsAll && !LibrusUtil.contains(nameShort, symbol) {
            return "\(rawSymbol ?? "null") \(rawName ?? "null")"
        }
        return rawName ?? ""
    }

    /// `LibrusApiClassrooms`
    func parseClassrooms(_ json: JSON) {
        for classroom in json.librusObjects("Classrooms") {
            guard let id = classroom.getLong("Id") else { continue }
            let name = LibrusContext.classroomName(name: classroom.getString("Name"), symbol: classroom.getString("Symbol"))
            data.classrooms[id] = Classroom(profileId: profileId, id: id, name: name)
        }
        data.setSyncNext(LibrusEndpoint.apiClassrooms, syncIn: 4 * LibrusConst.day)
    }

    // MARK: Lessons

    /// `LibrusApiLessons` — przypisania nauczyciel/przedmiot/klasa (pamięć podręczna).
    func parseLessons(_ json: JSON) {
        var lessons: [LibrusLesson] = []
        for lesson in json.librusObjects("Lessons") {
            guard let id = lesson.getLong("Id"),
                  let teacherId = lesson.getJsonObject("Teacher")?.getLong("Id"),
                  let subjectId = lesson.getJsonObject("Subject")?.getLong("Id") else { continue }
            let teamId = lesson.getJsonObject("Class")?.getLong("Id")
            lessons.append(LibrusLesson(lessonId: id, teacherId: teacherId, subjectId: subjectId, teamId: teamId))
        }
        putLibrusLessons(lessons)
        data.setSyncNext(LibrusEndpoint.apiLessons, syncIn: 4 * LibrusConst.day)
    }

    // MARK: Timetables

    /// Początek tygodnia, dla którego pobierany jest plan lekcji.
    func timetableWeekStart() -> SDate {
        if let arg = data.arguments?.getString("weekStart"), let date = SDate.fromYmd(arg) { return date }
        let today = SDate.today
        var weekStart = today.weekStart
        if today.weekDay > 4 { weekStart = weekStart.adding(days: 7) }
        return weekStart
    }

    /// `LibrusApiTimetables`
    func parseTimetables(_ json: JSON, weekStart: SDate) {
        let weekEnd = weekStart.adding(days: 6)
        let days = json.getJsonObject("Timetable")?.objectValue ?? [:]
        for dateString in days.keys.sorted() {
            guard let lessonDate = SDate.fromYmd(dateString) else { continue }
            let day = days[dateString]?.arrayValue ?? []
            var lessonsFound = false
            for rangeEl in day {
                let lessonRange = (rangeEl.arrayValue ?? []).filter { $0.isObject }
                if !lessonRange.isEmpty { lessonsFound = true }
                for lesson in lessonRange { parseTimetableLesson(lessonDate, lesson) }
            }
            if day.isEmpty || !lessonsFound {
                var lesson = Lesson(profileId: profileId, id: Int64(lessonDate.value))
                lesson.type = Lesson.typeNoLessons
                lesson.date = lessonDate
                data.lessons.append(lesson)
            }
        }
        if timetableNotPublic { timetableNotPublic = false }
        data.toRemove.append(.timetableBetween(weekStart, weekEnd))
        data.setSyncNext(LibrusEndpoint.apiTimetables, syncIn: SYNC_ALWAYS)
    }

    private func parseTimetableLesson(_ lessonDate: SDate, _ lesson: JSON) {
        guard let profile = data.profile else { return }
        let isSubstitution = lesson.getBoolean("IsSubstitutionClass") ?? false
        let isCancelled = lesson.getBoolean("IsCanceled") ?? false
        guard let lessonNo = lesson.getInt("LessonNo"),
              let startTime = STime.fromHm(lesson.getString("HourFrom")),
              let endTime = STime.fromHm(lesson.getString("HourTo")) else { return }
        let subjectId = lesson.getJsonObject("Subject")?.getLong("Id")
        let teacherId = lesson.getJsonObject("Teacher")?.getLong("Id")
        let classroomId = lesson.getJsonObject("Classroom")?.getLong("Id") ?? -1
        let virtualClassId = lesson.getJsonObject("VirtualClass")?.getLong("Id")
        let teamId = lesson.getJsonObject("Class")?.getLong("Id") ?? virtualClassId

        var l = Lesson(profileId: profileId, id: -1)
        if isSubstitution && isCancelled {
            // lekcja przeniesiona — źródło
            guard let newDate = SDate.fromYmd(lesson.getString("NewDate")),
                  let newLessonNo = lesson.getInt("NewLessonNo"),
                  let newStart = STime.fromHm(lesson.getString("NewHourFrom")),
                  let newEnd = STime.fromHm(lesson.getString("NewHourTo")) else { return }
            let newClassroomId = lesson.getJsonObject("NewClassroom")?.getLong("Id") ?? -1
            let newVirtualClassId = lesson.getJsonObject("NewVirtualClass")?.getLong("Id")
            l.type = Lesson.typeShiftedSource
            l.oldDate = lessonDate
            l.oldLessonNumber = lessonNo
            l.oldStartTime = startTime
            l.oldEndTime = endTime
            l.oldSubjectId = subjectId
            l.oldTeacherId = teacherId
            l.oldTeamId = teamId
            l.oldClassroom = data.classrooms[classroomId]?.name
            l.date = newDate
            l.lessonNumber = newLessonNo
            l.startTime = newStart
            l.endTime = newEnd
            l.subjectId = lesson.getJsonObject("NewSubject")?.getLong("Id")
            l.teacherId = lesson.getJsonObject("NewTeacher")?.getLong("Id")
            l.teamId = lesson.getJsonObject("NewClass")?.getLong("Id") ?? newVirtualClassId
            l.classroom = data.classrooms[newClassroomId]?.name
        } else if isSubstitution {
            // zastępstwo lub lekcja przeniesiona — cel
            guard let oldDate = SDate.fromYmd(lesson.getString("OrgDate")),
                  let oldLessonNo = lesson.getInt("OrgLessonNo"),
                  let oldStart = STime.fromHm(lesson.getString("OrgHourFrom")),
                  let oldEnd = STime.fromHm(lesson.getString("OrgHourTo")) else { return }
            let oldClassroomId = lesson.getJsonObject("OrgClassroom")?.getLong("Id") ?? -1
            let oldVirtualClassId = lesson.getJsonObject("OrgVirtualClass")?.getLong("Id")
            l.type = lessonDate == oldDate && lessonNo == oldLessonNo ? Lesson.typeChange : Lesson.typeShiftedTarget
            l.oldDate = oldDate
            l.oldLessonNumber = oldLessonNo
            l.oldStartTime = oldStart
            l.oldEndTime = oldEnd
            l.oldSubjectId = lesson.getJsonObject("OrgSubject")?.getLong("Id")
            l.oldTeacherId = lesson.getJsonObject("OrgTeacher")?.getLong("Id")
            l.oldTeamId = lesson.getJsonObject("OrgClass")?.getLong("Id") ?? oldVirtualClassId
            l.oldClassroom = data.classrooms[oldClassroomId]?.name
            l.date = lessonDate
            l.lessonNumber = lessonNo
            l.startTime = startTime
            l.endTime = endTime
            l.subjectId = subjectId
            l.teacherId = teacherId
            l.teamId = teamId
            l.classroom = data.classrooms[classroomId]?.name
        } else if isCancelled {
            l.type = Lesson.typeCancelled
            l.oldDate = lessonDate
            l.oldLessonNumber = lessonNo
            l.oldStartTime = startTime
            l.oldEndTime = endTime
            l.oldSubjectId = subjectId
            l.oldTeacherId = teacherId
            l.oldTeamId = teamId
            l.oldClassroom = data.classrooms[classroomId]?.name
        } else {
            l.type = Lesson.typeNormal
            l.date = lessonDate
            l.lessonNumber = lessonNo
            l.startTime = startTime
            l.endTime = endTime
            l.subjectId = subjectId
            l.teacherId = teacherId
            l.teamId = teamId
            l.classroom = data.classrooms[classroomId]?.name
        }
        l.id = l.buildId()
        l.ownerId = l.buildOwnerId()
        let seen = profile.empty || lessonDate < SDate.today
        if l.type != Lesson.typeNormal {
            data.metadata.append(Metadata(profileId: profileId, thingType: .lessonChange, thingId: l.id, seen: seen, notified: seen))
        }
        data.lessons.append(l)
    }
}
