//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Testy parsowania odpowiedzi API Librusa (`api.librus.pl/2.0`).
//

import XCTest
@testable import SzkolnyKit
@testable import SzkolnyLibrus

final class LibrusApiTests: XCTestCase {
    typealias F = LibrusFixtures

    private func context(empty: Bool = false, existing: ProfileData? = nil, arguments: JSON? = nil) -> LibrusContext {
        LibrusContext(F.syncData(empty: empty, existing: existing, arguments: arguments))
    }

    // MARK: Struktura

    func testMe() {
        let ctx = context()
        ctx.parseMe(F.json(F.me))
        XCTAssertEqual(ctx.data.profile?.studentNameLong, "Jan Kowalski")
        XCTAssertEqual(ctx.data.profile?.accountName, "Anna Kowalska")
        XCTAssertTrue(ctx.isPremium)
        XCTAssertNotNil(ctx.data.endpointTimers[LibrusEndpoint.apiMe])
    }

    func testSchoolsAndClasses() {
        let ctx = context()
        ctx.parseSchools(F.json(F.schools))
        XCTAssertEqual(ctx.schoolName, "1234spn5ijp_warszawa")
        XCTAssertEqual(ctx.data.lessonRanges.keys.sorted(), [1, 2, 3])
        XCTAssertEqual(ctx.data.lessonRanges[2]?.startTime, STime(8, 55))
        XCTAssertEqual(ctx.data.lessonRanges[2]?.endTime, STime(9, 40))

        ctx.parseClasses(F.json(F.classes))
        let team = ctx.data.teams[77]
        XCTAssertEqual(team?.name, "7b")
        XCTAssertEqual(team?.type, Team.typeClass)
        XCTAssertEqual(team?.code, "1234spn5ijp_warszawa:7b")
        XCTAssertEqual(team?.teacherId, 10)
        XCTAssertEqual(ctx.unitId, 12)
        XCTAssertEqual(ctx.data.profile?.studentClassName, "7b")
        XCTAssertEqual(ctx.data.profile?.dateSemester2Start, SDate(2025, 1, 26))
        XCTAssertEqual(ctx.data.profile?.dateYearEnd, SDate(2025, 6, 27))

        ctx.parseVirtualClasses(F.json(F.virtualClasses))
        XCTAssertEqual(ctx.data.teams[901]?.type, Team.typeVirtual)
        XCTAssertEqual(ctx.data.teams[901]?.teacherId, 11)
        XCTAssertEqual(ctx.data.teams[902]?.teacherId, -1)

        ctx.parseUnits(F.json(F.units))
        XCTAssertEqual(ctx.startPointsSemester1, 100)
        XCTAssertEqual(ctx.startPointsSemester2, 100)
        XCTAssertFalse(ctx.enablePointGrades)
        XCTAssertTrue(ctx.enableDescriptiveGrades)
    }

    func testUsersSubjectsClassrooms() {
        let ctx = context()
        ctx.data.teachers[10] = {
            var t = Teacher(profileId: 1, id: 10, name: "x", surname: "y")
            t.loginId = "u10"
            return t
        }()
        ctx.parseUsers(F.json(F.users))
        XCTAssertEqual(ctx.data.teachers[10]?.fullName, "Maria Nowak")
        XCTAssertEqual(ctx.data.teachers[10]?.loginId, "u10")
        XCTAssertTrue(ctx.data.teachers[11]?.isType(Teacher.typePedagogue) ?? false)
        XCTAssertTrue(ctx.data.teachers[12]?.isType(Teacher.typeSchoolAdmin) ?? false)

        ctx.parseSubjects(F.json(F.subjects))
        XCTAssertEqual(ctx.data.subjects[100]?.longName, "Matematyka")
        XCTAssertEqual(ctx.data.subjects[100]?.shortName, "mat")
        XCTAssertEqual(ctx.data.subjects[1]?.longName, "Zachowanie")

        ctx.parseClassrooms(F.json(F.classrooms))
        XCTAssertEqual(ctx.data.classrooms[1]?.name, "SG Sala gimnastyczna")
        XCTAssertEqual(ctx.data.classrooms[2]?.name, "Pracownia 12")

        ctx.parseLessons(F.json(F.lessons))
        XCTAssertEqual(ctx.librusLesson(5001), .init(lessonId: 5001, teacherId: 10, subjectId: 100, teamId: 77))
        XCTAssertEqual(ctx.librusLesson(5002)?.teamId, nil)
        XCTAssertNil(ctx.librusLesson(5003))
    }

    // MARK: Plan lekcji

    func testTimetable() {
        let monday = SDate.today.weekStart.adding(days: 7)
        let ctx = context(arguments: ["weekStart": .string(monday.stringYmd)])
        ctx.parseClassrooms(F.json(F.classrooms))
        ctx.timetableNotPublic = true
        XCTAssertEqual(ctx.timetableWeekStart(), monday)
        ctx.parseTimetables(F.json(F.timetable(monday)), weekStart: monday)

        let lessons = ctx.data.lessons
        XCTAssertEqual(lessons.count, 5)
        let normal = lessons.first { $0.type == Lesson.typeNormal }
        XCTAssertEqual(normal?.date, monday)
        XCTAssertEqual(normal?.lessonNumber, 1)
        XCTAssertEqual(normal?.classroom, "Pracownia 12")
        XCTAssertEqual(normal?.teamId, 77)

        let cancelled = lessons.first { $0.type == Lesson.typeCancelled }
        XCTAssertEqual(cancelled?.oldDate, monday)
        XCTAssertEqual(cancelled?.oldSubjectId, 101)
        XCTAssertNil(cancelled?.date)

        let change = lessons.first { $0.type == Lesson.typeChange }
        XCTAssertEqual(change?.subjectId, 102)
        XCTAssertEqual(change?.oldSubjectId, 100)
        XCTAssertEqual(change?.teamId, 901)
        XCTAssertEqual(change?.classroom, "SG Sala gimnastyczna")
        XCTAssertEqual(change?.oldClassroom, "Pracownia 12")

        let shifted = lessons.first { $0.type == Lesson.typeShiftedSource }
        XCTAssertEqual(shifted?.oldDate, monday.adding(days: 1))
        XCTAssertEqual(shifted?.date, monday.adding(days: 2))
        XCTAssertEqual(shifted?.lessonNumber, 1)
        XCTAssertEqual(shifted?.classroom, "chemia")

        let noLessons = lessons.first { $0.type == Lesson.typeNoLessons }
        XCTAssertEqual(noLessons?.date, monday.adding(days: 2))
        XCTAssertEqual(noLessons?.id, Int64(monday.adding(days: 2).value))

        XCTAssertEqual(ctx.data.metadata.filter { $0.thingType == .lessonChange }.count, 3)
        XCTAssertTrue(ctx.data.metadata.allSatisfy { !$0.seen && !$0.notified })
        XCTAssertEqual(ctx.data.toRemove, [.timetableBetween(monday, monday.adding(days: 6))])
        XCTAssertFalse(ctx.timetableNotPublic)
        XCTAssertEqual(ctx.data.endpointTimers[LibrusEndpoint.apiTimetables]?.nextSync, SYNC_ALWAYS)
        // ID lekcji są unikalne
        XCTAssertEqual(Set(lessons.map(\.id)).count, lessons.count)
    }

    // MARK: Oceny

    func testGrades() {
        let ctx = context()
        ctx.parseGradeCategories(F.json(F.gradeCategories))
        ctx.parseGradeComments(F.json(F.gradeComments), behaviour: false)
        XCTAssertEqual(ctx.data.gradeCategory(1, type: GradeCategory.typeNormal)?.text, "Sprawdzian")
        XCTAssertEqual(ctx.data.gradeCategory(1, type: GradeCategory.typeNormal)?.weight, 3)
        XCTAssertEqual(ctx.data.gradeCategory(1, type: GradeCategory.typeNormal)?.color, LibrusConst.color(2))
        XCTAssertEqual(ctx.data.gradeCategory(2, type: GradeCategory.typeNormal)?.weight, 0)
        XCTAssertEqual(ctx.data.gradeCategory(2, type: GradeCategory.typeNormal)?.color, LibrusConst.colorBlue)
        XCTAssertEqual(ctx.data.gradeCategory(40, type: GradeCategory.typeNormalComment)?.text, "Bardzo dobrze")
        XCTAssertNil(ctx.data.gradeCategory(41, type: GradeCategory.typeNormalComment))

        ctx.parseGrades(F.json(F.grades))
        let grades = Dictionary(uniqueKeysWithValues: ctx.data.grades.map { ($0.id, $0) })
        XCTAssertEqual(grades.count, 6)
        XCTAssertEqual(grades[1001]?.value, GradesManager.value(of: "4+"))
        XCTAssertEqual(grades[1001]?.weight, 3)
        XCTAssertEqual(grades[1001]?.category, "Sprawdzian")
        XCTAssertEqual(grades[1001]?.description, "Bardzo dobrze")
        XCTAssertEqual(grades[1001]?.teacherId, 10)
        XCTAssertEqual(grades[1001]?.addedDate, SDate.isoToMillis("2024-10-01 10:00:00"))
        XCTAssertEqual(grades[1002]?.parentId, 1003)
        XCTAssertEqual(grades[1002]?.weight, 0)
        XCTAssertTrue(grades[1003]?.isImprovement ?? false)
        XCTAssertEqual(grades[1004]?.weight, 0)
        XCTAssertEqual(grades[1004]?.color, LibrusConst.color(99))
        XCTAssertEqual(grades[1005]?.type, Grade.typeSemester1Proposed)
        XCTAssertEqual(grades[1005]?.teacherId, -1)
        XCTAssertEqual(grades[1006]?.type, Grade.typeYearFinal)
        XCTAssertEqual(ctx.data.toRemove.count, 7)
        XCTAssertEqual(ctx.data.metadata.filter { $0.thingType == .grade }.count, 6)
    }

    func testPointDescriptiveAndTextGrades() {
        let ctx = context()
        ctx.parsePointGradeCategories(F.json(F.pointGradeCategories))
        ctx.parsePointGrades(F.json(F.pointGrades))
        XCTAssertEqual(ctx.data.grades.count, 1)
        XCTAssertEqual(ctx.data.grades[0].type, Grade.typePointAvg)
        XCTAssertEqual(ctx.data.grades[0].value, 15)
        XCTAssertEqual(ctx.data.grades[0].valueMax, 20)
        XCTAssertEqual(ctx.data.grades[0].weight, 2)
        XCTAssertEqual(ctx.data.grades[0].category, "Test punktowy")

        let ctx2 = context()
        ctx2.parseGradeCategories(F.json(F.gradeCategories))
        ctx2.parseDescriptiveGradeCategories(F.json(F.descriptiveSkills))
        ctx2.parseDescriptiveGrades(F.json(F.baseTextGrades))
        let g = Dictionary(uniqueKeysWithValues: ctx2.data.grades.map { ($0.id, $0) })
        XCTAssertEqual(g[5001]?.type, Grade.typeDescriptiveText)
        XCTAssertEqual(g[5001]?.category, "Czytanie ze zrozumieniem")
        XCTAssertEqual(g[5001]?.description, "Uczeń czyta płynnie.")
        XCTAssertEqual(g[5001]?.name, " ")
        XCTAssertEqual(g[5002]?.type, Grade.typeText)
        XCTAssertEqual(g[5002]?.category, "Sprawdzian")
        XCTAssertEqual(ctx2.data.toRemove.count, 2)

        ctx2.parseTextGrades(F.json(F.descriptiveGrades))
        let t = ctx2.data.grades.first { $0.id == 6001 }
        XCTAssertEqual(t?.type, Grade.typeDescriptive)
        XCTAssertEqual(t?.name, "bdb")
        XCTAssertEqual(t?.description, "bardzo dobrze")
        XCTAssertEqual(t?.comment, "Brawo")
    }

    func testBehaviourGrades() {
        let ctx = context()
        ctx.startPointsSemester1 = 100
        ctx.startPointsSemester2 = 0
        ctx.parseBehaviourGradeCategories(F.json(F.behaviourCategories))
        ctx.parseGradeComments(F.json(F.behaviourComments), behaviour: true)
        ctx.parseBehaviourGrades(F.json(F.behaviourGrades))
        let g = Dictionary(uniqueKeysWithValues: ctx.data.grades.map { ($0.id, $0) })
        XCTAssertEqual(g.count, 5)
        XCTAssertEqual(g[-101]?.name, "100")
        XCTAssertEqual(g[-101]?.description, "Punkty startowe: semestr 1")
        XCTAssertEqual(g[-101]?.addedDate, SDate(2024, 9, 2).millis)
        XCTAssertNil(g[-102])
        XCTAssertEqual(g[4001]?.name, "+10")
        XCTAssertEqual(g[4001]?.color, LibrusConst.color(16))
        XCTAssertEqual(g[4001]?.category, "Pomoc kolegom")
        XCTAssertEqual(g[4001]?.description, "pomoc na lekcji")
        XCTAssertEqual(g[4001]?.valueMax, 20)
        XCTAssertEqual(g[4001]?.subjectId, 1)
        XCTAssertEqual(g[4002]?.name, "-5,5")
        XCTAssertEqual(g[4002]?.color, LibrusConst.color(26))
        XCTAssertEqual(g[4002]?.description, "Spóźnienie")
        XCTAssertEqual(g[4002]?.comment, "")
        XCTAssertEqual(g[4003]?.name, "bdb")
        XCTAssertEqual(g[4003]?.description, "bardzo dobre")
        XCTAssertEqual(g[4003]?.color, LibrusConst.color(12))
        XCTAssertEqual(g[4004]?.name, "x")
        XCTAssertEqual(g[4004]?.value, 5)
        XCTAssertEqual(ctx.data.metadata.first { $0.thingId == -101 }?.notified, true)
    }

    // MARK: Terminarz

    func testEventsAndMeetings() {
        let date = SDate.today.adding(days: 3)
        let ctx = context()
        ctx.parseSchools(F.json(F.schools))
        ctx.parseClasses(F.json(F.classes))
        ctx.parseEventTypes(F.json(F.eventTypes))
        XCTAssertEqual(ctx.data.eventTypes[30]?.color, LibrusConst.color(10))
        XCTAssertEqual(ctx.data.eventTypes[31]?.color, LibrusConst.color(nil))

        ctx.parseEvents(F.json(F.events(date)))
        let e = Dictionary(uniqueKeysWithValues: ctx.data.events.map { ($0.id, $0) })
        XCTAssertEqual(e[801]?.topic, "Sprawdzian z ułamków")
        XCTAssertEqual(e[801]?.time, STime(8, 55))
        XCTAssertEqual(e[801]?.type, 30)
        XCTAssertEqual(e[801]?.teamId, 77)
        XCTAssertEqual(e[802]?.time, STime(7, 30))
        XCTAssertEqual(e[802]?.topic, "Wycieczka\n\nSpotkanie - https://example.com/meet")
        XCTAssertEqual(ctx.data.toRemove, [.eventsFutureExceptTypes([Event.typeHomework, Event.typePtMeeting])])

        ctx.parsePtMeetings(F.json(F.ptMeetings))
        let m = ctx.data.events.filter { $0.type == Event.typePtMeeting }
        XCTAssertEqual(m.count, 2)
        XCTAssertEqual(m.first { $0.id == 900 }?.time, STime(17, 0))
        XCTAssertNil(m.first { $0.id == 901 }?.time)
        XCTAssertEqual(m.first?.teamId, 77)

        ctx.parseTeacherFreeDays(F.json(F.teacherFreeDays))
        XCTAssertEqual(ctx.data.teacherAbsences.count, 1)
        XCTAssertEqual(ctx.data.teacherAbsences[0].timeFrom, STime(8, 0))
        XCTAssertEqual(ctx.data.endpointTimers[LibrusEndpoint.apiTeacherFreeDays]?.featureType, .agenda)
    }

    func testLuckyNumber() {
        let tomorrow = SDate.today.adding(days: 1)
        let ctx = context()
        ctx.parseLuckyNumber(F.json(F.luckyNumber(tomorrow)))
        XCTAssertEqual(ctx.data.luckyNumbers.first?.number, 13)
        XCTAssertEqual(ctx.data.luckyNumbers.first?.date, tomorrow)
        XCTAssertEqual(ctx.data.endpointTimers[LibrusEndpoint.apiLuckyNumber]?.nextSync, tomorrow.combine(with: STime(15, 0)))
        XCTAssertEqual(ctx.data.metadata.first?.thingId, Int64(tomorrow.value))

        let ctx2 = context()
        ctx2.parseLuckyNumber(.null)
        XCTAssertTrue(ctx2.data.luckyNumbers.isEmpty)
        XCTAssertGreaterThan(ctx2.data.endpointTimers[LibrusEndpoint.apiLuckyNumber]?.nextSync ?? 0, currentTimeMillis() + 86_400_000)
    }

    // MARK: Uwagi, frekwencja, ogłoszenia

    func testNotices() {
        let ctx = context()
        ctx.parseNoticeTypes(F.json(F.noticeTypes))
        ctx.parseNotices(F.json(F.notices))
        let n = Dictionary(uniqueKeysWithValues: ctx.data.notices.map { ($0.id, $0) })
        XCTAssertEqual(n[11]?.type, Notice.typeNegative)
        XCTAssertEqual(n[11]?.category, "Zachowanie na lekcji")
        XCTAssertEqual(n[11]?.semester, 1)
        XCTAssertEqual(n[12]?.type, Notice.typePositive)
        XCTAssertEqual(n[12]?.semester, 2)
        XCTAssertEqual(n[13]?.type, Notice.typeNeutral)
        XCTAssertEqual(n[12]?.addedDate, SDate(2025, 3, 1).millis)
    }

    func testAttendance() {
        let ctx = context()
        ctx.parseSchools(F.json(F.schools))
        ctx.parseLessons(F.json(F.lessons))
        ctx.parseAttendanceTypes(F.json(F.attendanceTypes))
        let types = ctx.data.attendanceTypes
        XCTAssertEqual(types[1]?.baseType, Attendance.typeAbsent)
        XCTAssertEqual(types[1]?.typeColor, Colors.argb(0xFF0000))
        XCTAssertEqual(types[1]?.typeShort, LibrusUtil.attendanceTypeShort(Attendance.typeAbsent))
        XCTAssertEqual(types[2]?.baseType, Attendance.typeBelated)
        XCTAssertEqual(types[3]?.baseType, Attendance.typeAbsentExcused)
        XCTAssertEqual(types[4]?.baseType, Attendance.typeReleased)
        XCTAssertEqual(types[100]?.baseType, Attendance.typePresent)
        XCTAssertEqual(types[200]?.baseType, Attendance.typePresentCustom)
        XCTAssertEqual(types[200]?.typeShort, "wy")
        XCTAssertEqual(types[201]?.baseType, Attendance.typeReleased)

        ctx.parseAttendances(F.json(F.attendances))
        let a = Dictionary(uniqueKeysWithValues: ctx.data.attendances.map { ($0.id, $0) })
        XCTAssertEqual(a.count, 4)
        XCTAssertEqual(a[123]?.teacherId, 10)
        XCTAssertEqual(a[123]?.subjectId, 100)
        XCTAssertEqual(a[123]?.startTime, STime(8, 0))
        XCTAssertEqual(a[123]?.lessonNumber, 1)
        XCTAssertEqual(a[124]?.teacherId, 12)
        XCTAssertEqual(a[124]?.subjectId, 101)
        XCTAssertEqual(a[125]?.subjectId, -1)
        XCTAssertEqual(a[126]?.baseType, Attendance.typeUnknown)
        XCTAssertEqual(a[126]?.typeName, "nieznany rodzaj")
        let meta = Dictionary(uniqueKeysWithValues: ctx.data.metadata.map { ($0.thingId, $0) })
        XCTAssertNil(meta[124]) // obecność — bez metadanych
        XCTAssertEqual(meta[123]?.seen, false)
        XCTAssertEqual(meta[125]?.seen, true) // obecność niestandardowa
        XCTAssertEqual(meta[126]?.seen, false)
    }

    func testAnnouncements() {
        let ctx = context()
        ctx.parseAnnouncements(F.json(F.announcements))
        XCTAssertEqual(ctx.data.announcements.count, 2)
        let first = ctx.data.announcements[0]
        XCTAssertEqual(first.id, "ab12cd".crc32)
        XCTAssertEqual(first.idString, "ab12cd")
        XCTAssertEqual(first.teacherId, 12)
        XCTAssertEqual(first.startDate, SDate(2025, 3, 1))
        XCTAssertEqual(ctx.data.setSeenMetadata.count, 2)
        XCTAssertEqual(ctx.data.setSeenMetadata[0].seen, true)
        XCTAssertEqual(ctx.data.setSeenMetadata[1].seen, false)
        XCTAssertEqual(ctx.data.metadata.count, 2)
    }

    // MARK: Scalanie z zapisanymi danymi

    func testMergeIntoProfileData() {
        let data = F.syncData()
        let ctx = LibrusContext(data)
        ctx.parseAnnouncements(F.json(F.announcements))
        ctx.parseNotices(F.json(F.notices))
        var stored = ProfileData(profileId: 1)
        let fresh = stored.apply(data)
        XCTAssertEqual(stored.announcements.count, 2)
        XCTAssertEqual(stored.isSeen(.announcement, "ab12cd".crc32), true)
        XCTAssertEqual(stored.isSeen(.announcement, "ef34".crc32), false)
        XCTAssertEqual(stored.notices.count, 3)
        XCTAssertFalse(fresh.isEmpty)
    }
}
