//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Testy przetwarzania odpowiedzi API Hebe (dane testowe z `HebeFixtures`).
//

import XCTest
import SzkolnyKit
@testable import SzkolnyVulcan

final class VulcanParsingTests: XCTestCase {
    private var data: SyncData!
    private var hebe: VulcanHebe!

    override func setUp() {
        super.setUp()
        data = VulcanTestEnv.syncData()
        hebe = VulcanTestEnv.hebe(data)
    }

    private func metadata(_ type: MetadataType, _ id: Int64) -> Metadata? {
        data.metadata.last { $0.thingType == type && $0.thingId == id }
    }

    // MARK: Uczniowie

    func testStudentsFirstLogin() throws {
        let data = VulcanTestEnv.syncData(profile: nil, loginStore: VulcanTestEnv.formLoginStore(id: 5))
        let hebe = VulcanTestEnv.hebe(data)
        hebe.session.copyFromLoginStore()
        let profiles = hebe.processStudents(VulcanTestEnv.list(HebeFixtures.students()), loginStoreId: 5)
        XCTAssertEqual(profiles.count, 2)

        let jan = profiles[0]
        XCTAssertEqual(jan.id, 5)
        XCTAssertEqual(jan.loginStoreId, 5)
        XCTAssertEqual(jan.loginStoreType, .vulcan)
        XCTAssertEqual(jan.name, "Jan Kowalski")
        XCTAssertEqual(jan.subname, "maria@example.com")
        XCTAssertEqual(jan.studentNameLong, "Jan Kowalski")
        XCTAssertEqual(jan.studentNameShort, "Jan K.")
        XCTAssertEqual(jan.accountName, "Maria Kowalska")
        XCTAssertEqual(jan.studentClassName, "3Ti")
        XCTAssertEqual(jan.userCode, "powiatwulkanowy_000088:1234")
        XCTAssertEqual(jan.dateSemester1Start, SDate(2026, 9, 1))
        XCTAssertEqual(jan.dateSemester2Start, SDate(2027, 2, 1))
        XCTAssertEqual(jan.dateYearEnd, SDate(2027, 6, 25))
        XCTAssertEqual(jan.studentSchoolYearStart, 2026)
        XCTAssertEqual(jan.getStudentData("symbol"), "powiatwulkanowy")
        XCTAssertEqual(jan.getStudentData("schoolSymbol"), "000088")
        XCTAssertEqual(jan.getStudentData("schoolShort"), "ZSE")
        XCTAssertEqual(jan.getStudentData("schoolName"), "powiatwulkanowy_000088")
        XCTAssertEqual(jan.getStudentData("hebeContext"), "Uczen")
        XCTAssertEqual(jan.getStudentData("senderAddressHash"), "ab12cd")
        for (key, value) in [("studentId", 1234), ("studentUnitId", 2), ("studentConstituentId", 3), ("studentLoginId", 1001),
                             ("studentSemesterId", 101), ("studentSemesterNumber", 1), ("semester1Id", 101),
                             ("semester2Id", 102)] {
            XCTAssertEqual(jan.getStudentData(key, default: -1), value, key)
        }

        let anna = profiles[1]
        XCTAssertEqual(anna.id, 6)
        XCTAssertEqual(anna.name, "Anna Kowalska")
        XCTAssertEqual(anna.studentClassName, "1A")
        XCTAssertEqual(anna.getStudentData("schoolShort"), "LO")
        XCTAssertEqual(anna.getStudentData("studentSemesterId", default: -1), 201)
        XCTAssertEqual(anna.getStudentData("semester2Id", default: -1), 202)
        XCTAssertEqual(anna.userCode, "powiatwulkanowy_000088:1235")
        // pierwsze logowanie nie zmienia danych synchronizacji
        XCTAssertNil(data.profile)
        XCTAssertTrue(data.endpointTimers.isEmpty)
    }

    func testStudentsSyncUpdatesProfile() {
        var profile = VulcanTestEnv.profile()
        profile.studentClassName = "2Ti"
        data.profile = profile
        let profiles = hebe.processStudents(VulcanTestEnv.list(HebeFixtures.students(currentSemester: 2)), loginStoreId: 1)
        XCTAssertEqual(profiles.count, 1)
        XCTAssertEqual(data.profile?.id, 1)
        XCTAssertEqual(data.profile?.studentClassName, "3Ti")
        XCTAssertEqual(data.profile?.getStudentData("studentSemesterId", default: -1), 102)
        XCTAssertEqual(data.profile?.getStudentData("studentSemesterNumber", default: -1), 2)
        XCTAssertEqual(data.teamClass?.name, "3Ti")
        XCTAssertNotNil(data.endpointTimers[VulcanEndpoint.hebeMain])
    }

    // MARK: Oceny

    func testGrades() throws {
        hebe.processGrades(VulcanTestEnv.list(HebeFixtures.grades))
        XCTAssertEqual(data.grades.count, 4)
        let normal = try XCTUnwrap(data.grades.first { $0.id == 5001 })
        XCTAssertEqual(normal.name, "5")
        XCTAssertEqual(normal.value, 5)
        XCTAssertEqual(normal.weight, 3)
        XCTAssertEqual(normal.type, Grade.typeNormal)
        XCTAssertEqual(normal.category, "Sprawdzian")
        XCTAssertEqual(normal.description, "Sprawdzian z funkcji")
        XCTAssertEqual(normal.color, VulcanHebe.gradeColor("5"))
        XCTAssertEqual(normal.semester, 1)
        XCTAssertEqual(normal.teacherId, 77)
        XCTAssertEqual(normal.subjectId, 11)
        XCTAssertEqual(normal.addedDate, 1795176000000)

        let points = try XCTUnwrap(data.grades.first { $0.id == 5002 })
        XCTAssertEqual(points.name, "75%")
        XCTAssertEqual(points.value, 0.75, accuracy: 0.0001)
        XCTAssertEqual(points.weight, 0)
        XCTAssertEqual(points.description, "15/20 dobrze - Kartkówka")
        XCTAssertEqual(points.color, 1234567)

        let comment = try XCTUnwrap(data.grades.first { $0.id == 5003 })
        XCTAssertEqual(comment.name, "nb")
        XCTAssertEqual(comment.weight, 0)
        XCTAssertEqual(comment.description, "Odpowiedź")

        // zerowy mianownik — zwykła ocena
        let zero = try XCTUnwrap(data.grades.first { $0.id == 5004 })
        XCTAssertEqual(zero.name, "3+")
        XCTAssertEqual(zero.value, 3.5)
        XCTAssertEqual(zero.teacherId, -1)

        XCTAssertEqual(data.teachers[77]?.fullName, "Anna Nowak")
        XCTAssertEqual(data.subjects[11]?.longName, "Matematyka")
        XCTAssertEqual(data.subjects[11]?.shortName, "mat")
        XCTAssertEqual(metadata(.grade, 5001)?.seen, false)
    }

    func testGradeSemesterFromPeriod() {
        hebe.processGrades(VulcanTestEnv.list(HebeFixtures.gradesSemester2))
        XCTAssertEqual(data.grades.first?.semester, 2)
    }

    func testGradeSummary() throws {
        hebe.processGradeSummary(VulcanTestEnv.list(HebeFixtures.gradeSummary))
        XCTAssertEqual(data.grades.count, 3)
        let proposed = try XCTUnwrap(data.grades.first { $0.type == Grade.typeSemester1Proposed && $0.subjectId == 11 })
        XCTAssertEqual(proposed.id, 11 * -100 - Int64(Grade.typeSemester1Proposed))
        XCTAssertEqual(proposed.name, "4")
        XCTAssertEqual(proposed.value, 4)
        XCTAssertEqual(proposed.semester, 1)
        let final = try XCTUnwrap(data.grades.first { $0.type == Grade.typeSemester1Final })
        XCTAssertEqual(final.id, -1100 - Int64(Grade.typeSemester1Final))
        XCTAssertEqual(final.name, "5")
        XCTAssertEqual(data.subjects[13]?.longName, "Historia")

        // 2. semestr
        data.grades = []
        hebe.session.semesterOverride = (102, 2)
        hebe.processGradeSummary(VulcanTestEnv.list(HebeFixtures.gradeSummary))
        XCTAssertEqual(Set(data.grades.map(\.type)), [Grade.typeSemester2Proposed, Grade.typeSemester2Final])
        XCTAssertTrue(data.grades.allSatisfy { $0.semester == 2 })
    }

    // MARK: Plan lekcji

    func testTimetable() throws {
        let from = SDate(2026, 12, 7), to = SDate(2026, 12, 20)
        hebe.processTimetable(lessons: VulcanTestEnv.list(HebeFixtures.timetable),
                              changes: VulcanTestEnv.list(HebeFixtures.timetableChanges), dateFrom: from, dateTo: to)
        XCTAssertEqual(data.toRemove, [.timetableBetween(from, to)])
        let lessons = data.lessons.filter { $0.type != Lesson.typeNoLessons }
        XCTAssertEqual(lessons.count, 5)
        // dni bez lekcji: 14 dni zakresu minus 7, 8, 9 i 10 grudnia
        let noLessons = data.lessons.filter { $0.type == Lesson.typeNoLessons }
        XCTAssertEqual(noLessons.count, 10)
        XCTAssertFalse(noLessons.contains { [7, 8, 9, 10].contains($0.date?.day ?? 0) })

        let normal = try XCTUnwrap(lessons.first { $0.type == Lesson.typeNormal })
        XCTAssertEqual(normal.date, SDate(2026, 12, 7))
        XCTAssertEqual(normal.lessonNumber, 1)
        XCTAssertEqual(normal.startTime, STime(8, 0))
        XCTAssertEqual(normal.endTime, STime(8, 45))
        XCTAssertEqual(normal.subjectId, 11)
        XCTAssertEqual(normal.teacherId, 77)
        XCTAssertEqual(normal.classroom, "12")
        XCTAssertEqual(normal.teamId, 50)
        XCTAssertEqual(data.teams[50]?.type, Team.typeClass)
        XCTAssertEqual(normal.id, normal.buildId())

        let cancelled = try XCTUnwrap(lessons.first { $0.type == Lesson.typeCancelled })
        XCTAssertNil(cancelled.date)
        XCTAssertEqual(cancelled.oldDate, SDate(2026, 12, 7))
        XCTAssertEqual(cancelled.oldLessonNumber, 2)
        XCTAssertEqual(cancelled.oldSubjectId, 12)
        XCTAssertEqual(cancelled.oldTeacherId, 78)
        XCTAssertEqual(cancelled.oldTeamId, 60)
        XCTAssertEqual(data.teams[60]?.name, "3Ti gr1")

        let change = try XCTUnwrap(lessons.first { $0.type == Lesson.typeChange })
        XCTAssertEqual(change.date, SDate(2026, 12, 8))
        XCTAssertEqual(change.oldDate, SDate(2026, 12, 8))
        XCTAssertEqual(change.teacherId, 79)
        XCTAssertEqual(change.oldTeacherId, 77)
        XCTAssertEqual(change.subjectId, 11)
        XCTAssertEqual(change.classroom, "5")
        XCTAssertEqual(data.teachers[79]?.fullName, "Ewa Wiśniewska")

        let source = try XCTUnwrap(lessons.first { $0.type == Lesson.typeShiftedSource })
        let target = try XCTUnwrap(lessons.first { $0.type == Lesson.typeShiftedTarget })
        XCTAssertEqual(source.oldDate, SDate(2026, 12, 9))
        XCTAssertEqual(source.oldLessonNumber, 3)
        XCTAssertEqual(source.date, SDate(2026, 12, 10))
        XCTAssertEqual(source.lessonNumber, 5)
        XCTAssertEqual(target.oldDate, SDate(2026, 12, 9))
        XCTAssertEqual(target.date, SDate(2026, 12, 10))
        XCTAssertEqual(target.lessonNumber, 5)
        XCTAssertEqual(target.startTime, STime(11, 50))
        XCTAssertEqual(target.subjectId, 12)
        XCTAssertEqual(target.teacherId, 78)
        XCTAssertEqual(target.classroom, "14")
        XCTAssertNotEqual(source.id, target.id)

        // metadane zmian: odwołana, zastępstwo, przesunięcie (z właściwymi ID)
        let changeMeta = data.metadata.filter { $0.thingType == .lessonChange }
        XCTAssertEqual(Set(changeMeta.map(\.thingId)), [cancelled.id, change.id, target.id])
        XCTAssertEqual(data.lessonRanges.keys.sorted(), [1, 2, 3, 5])
    }

    func testTimetableShiftCancelsChange() throws {
        // zastępstwo na miejscu, na które przesunięto inną lekcję → odwołane
        let lessons = VulcanTestEnv.list(#"""
        [
          {"Date": {"Date": "2026-12-09"}, "TimeSlot": {"Start": "09:50", "End": "10:35", "Position": 3},
           "Subject": {"Id": 12, "Name": "Fizyka"}, "Visible": true, "Change": {"Id": 902, "Type": 3}},
          {"Date": {"Date": "2026-12-10"}, "TimeSlot": {"Start": "11:50", "End": "12:35", "Position": 5},
           "Subject": {"Id": 11, "Name": "Matematyka"}, "Visible": true, "Change": {"Id": 903, "Type": 2}}
        ]
        """#)
        let changes = VulcanTestEnv.list(#"""
        [
          {"Id": 902, "LessonDate": {"Date": "2026-12-10"}, "TimeSlot": {"Start": "11:50", "End": "12:35", "Position": 5}},
          {"Id": 903, "LessonDate": {"Date": "2026-12-10"}, "TimeSlot": {"Start": "11:50", "End": "12:35", "Position": 5},
           "TeacherPrimary": {"Id": 79, "Name": "Ewa", "Surname": "Wiśniewska"}}
        ]
        """#)
        hebe.processTimetable(lessons: lessons, changes: changes, dateFrom: SDate(2026, 12, 7), dateTo: SDate(2026, 12, 13))
        let cancelled = try XCTUnwrap(data.lessons.first { $0.oldSubjectId == 11 })
        XCTAssertEqual(cancelled.type, Lesson.typeCancelled)
        XCTAssertNil(cancelled.date)
        XCTAssertNil(cancelled.teacherId)
    }

    func testTimetableRange() {
        // środa → od poniedziałku poprzedniego tygodnia
        XCTAssertEqual(hebe.timetableRange(today: SDate(2026, 12, 9)).from, SDate(2026, 11, 30))
        XCTAssertEqual(hebe.timetableRange(today: SDate(2026, 12, 9)).to, SDate(2026, 12, 13))
        // sobota → od bieżącego tygodnia
        XCTAssertEqual(hebe.timetableRange(today: SDate(2026, 12, 12)).from, SDate(2026, 12, 7))
        // argument weekStart
        data.arguments = ["weekStart": "2027-01-04"]
        XCTAssertEqual(hebe.timetableRange(today: SDate(2026, 12, 9)).from, SDate(2027, 1, 4))
        XCTAssertEqual(hebe.timetableRange(today: SDate(2026, 12, 9)).to, SDate(2027, 1, 17))
    }

    // MARK: Sprawdziany i zadania

    func testExams() throws {
        data.teams[50] = Team(profileId: 1, id: 50, name: "3Ti", type: Team.typeClass, code: nil, teacherId: -1)
        hebe.processExams(VulcanTestEnv.list(HebeFixtures.exams))
        XCTAssertEqual(data.events.map(\.id), [3001, 3002, 3004])
        let exam = data.events[0]
        XCTAssertEqual(exam.type, Event.typeExam)
        XCTAssertEqual(exam.topic, "Funkcje kwadratowe")
        XCTAssertEqual(exam.date, SDate(2026, 12, 8))
        XCTAssertEqual(exam.subjectId, 11)
        XCTAssertEqual(exam.teacherId, 77)
        XCTAssertEqual(exam.teamId, 50)
        XCTAssertEqual(exam.addedDate, 1794735000000)
        XCTAssertEqual(data.events[1].type, Event.typeShortQuiz)
        XCTAssertEqual(data.events[1].teamId, 60)
        XCTAssertEqual(data.events[2].type, Event.typeDefault)
        XCTAssertEqual(data.events[2].teacherId, -1)
        XCTAssertEqual(metadata(.event, 3001)?.seen, false)
    }

    func testExamTimeFromTimetable() {
        var lesson = Lesson(profileId: 1, id: 1)
        lesson.date = SDate(2026, 12, 8)
        lesson.subjectId = 11
        lesson.startTime = STime(10, 45)
        data.lessons = [lesson]
        hebe.processExams(VulcanTestEnv.list(HebeFixtures.exams))
        XCTAssertEqual(data.events.first?.time, STime(10, 45))
        XCTAssertNil(data.events.last?.time)
    }

    func testHomework() throws {
        hebe.processHomework(VulcanTestEnv.list(HebeFixtures.homework))
        XCTAssertEqual(data.events.count, 2)
        let hw = data.events[0]
        XCTAssertEqual(hw.id, 4001)
        XCTAssertEqual(hw.type, Event.typeHomework)
        XCTAssertEqual(hw.topic, "Zadania 1-5 str. 20")
        XCTAssertEqual(hw.date, SDate(2026, 12, 14))
        XCTAssertEqual(hw.addedDate, 1796112000000)
        XCTAssertEqual(hw.attachmentNames, ["zadania.pdf:https://1drv.ms/b/s!zadania"])
        XCTAssertEqual(hw.attachmentIds, ["zadania.pdf:https://1drv.ms/b/s!zadania".crc32])
        XCTAssertFalse(data.events[1].hasAttachments)
        XCTAssertEqual(metadata(.homework, 4001)?.seen, false)
    }

    // MARK: Frekwencja, uwagi, numerek

    func testAttendance() throws {
        hebe.processAttendance(VulcanTestEnv.list(HebeFixtures.attendance))
        XCTAssertEqual(data.attendances.map(\.id), [6001, 6002, 6003, 6004])
        let absent = data.attendances[0]
        XCTAssertEqual(absent.baseType, Attendance.typeAbsent)
        XCTAssertEqual(absent.typeName, "nieobecność")
        XCTAssertEqual(absent.typeShort, "nb")
        XCTAssertEqual(absent.typeSymbol, "nb")
        XCTAssertEqual(absent.typeColor, Int(Int32(bitPattern: 0xffffa687)))
        XCTAssertEqual(absent.date, SDate(2026, 12, 1))
        XCTAssertEqual(absent.startTime, STime(9, 50))
        XCTAssertEqual(absent.lessonNumber, 3)
        XCTAssertEqual(absent.lessonTopic, "Funkcje")
        XCTAssertEqual(absent.semester, 1)
        XCTAssertEqual(absent.teacherId, 77)
        XCTAssertEqual(absent.subjectId, 11)
        XCTAssertTrue(absent.isCounted)

        XCTAssertEqual(data.attendances[1].baseType, Attendance.typePresent)
        XCTAssertEqual(data.attendances[1].typeShort, "ob")
        XCTAssertEqual(data.attendances[2].baseType, Attendance.typeBelated)
        XCTAssertEqual(data.attendances[2].typeShort, "sp")
        XCTAssertEqual(data.teachers[80]?.fullName, "Marek Lewandowski")
        XCTAssertEqual(data.subjects[14]?.longName, "Chemia")
        let released = data.attendances[3]
        XCTAssertEqual(released.baseType, Attendance.typeReleased)
        XCTAssertEqual(released.typeShort, "zs")
        XCTAssertFalse(released.isCounted)

        // metadane tylko dla nieobecności, spóźnień itp.
        XCTAssertEqual(Set(data.metadata.filter { $0.thingType == .attendance }.map(\.thingId)), [6001, 6003, 6004])
        XCTAssertEqual(metadata(.attendance, 6001)?.seen, false)
    }

    func testAttendanceBaseTypes() {
        func type(_ json: String) -> Int { VulcanHebe.attendanceBaseType(VulcanTestEnv.json(json)) }
        XCTAssertEqual(type(#"{"Absence": true, "AbsenceJustified": true}"#), Attendance.typeAbsentExcused)
        XCTAssertEqual(type(#"{"Late": true, "AbsenceJustified": true}"#), Attendance.typeBelatedExcused)
        XCTAssertEqual(type(#"{"Presence": true, "CategoryId": 9}"#), Attendance.typePresentCustom)
        XCTAssertEqual(type(#"{"Presence": false}"#), Attendance.typeUnknown)
    }

    func testNotices() throws {
        hebe.processNotices(VulcanTestEnv.list(HebeFixtures.notices))
        XCTAssertEqual(data.notices.map(\.id), [7001, 7002])
        let praise = data.notices[0]
        XCTAssertEqual(praise.type, Notice.typePositive)
        XCTAssertEqual(praise.text, "Za udział w konkursie")
        XCTAssertEqual(praise.category, "Pochwała")
        XCTAssertEqual(praise.points, 10)
        XCTAssertEqual(praise.teacherId, 77)
        XCTAssertEqual(praise.semester, 1)
        XCTAssertEqual(praise.addedDate, 1795176000000)
        XCTAssertEqual(data.notices[1].type, Notice.typeNeutral)
        XCTAssertNil(data.notices[1].category)
        XCTAssertNil(data.notices[1].points)
        XCTAssertEqual(metadata(.notice, 7002)?.seen, false)
    }

    func testNoticesMergedWithExisting() {
        var existing = ProfileData(profileId: 1)
        existing.notices = [
            Notice(profileId: 1, id: 7000, type: Notice.typeNeutral, semester: 1, text: "Starsza", category: nil, points: nil,
                   teacherId: -1, addedDate: 1),
            Notice(profileId: 1, id: 7001, type: Notice.typeNeutral, semester: 1, text: "Przed zmianą", category: nil,
                   points: nil, teacherId: -1, addedDate: 1),
        ]
        data = VulcanTestEnv.syncData(existing: existing)
        hebe = VulcanTestEnv.hebe(data)
        hebe.processNotices(VulcanTestEnv.list(HebeFixtures.notices))
        XCTAssertEqual(data.notices.map(\.id), [7000, 7001, 7002])
        XCTAssertEqual(data.notices[1].text, "Za udział w konkursie")
        // brak nowych uwag — lista bez zmian (zapisane nie są usuwane)
        data.notices = []
        hebe.processNotices([])
        XCTAssertTrue(data.notices.isEmpty)
    }

    func testLuckyNumber() {
        let monday = SDate(2026, 12, 7)
        let next = hebe.processLuckyNumber(VulcanTestEnv.json(HebeFixtures.luckyNumber), today: monday, now: STime(8, 0))
        XCTAssertEqual(next, SDate(2026, 12, 8).millis)
        XCTAssertEqual(data.luckyNumbers.first?.number, 13)
        XCTAssertEqual(data.luckyNumbers.first?.date, monday)
        XCTAssertEqual(metadata(.luckyNumber, Int64(monday.value))?.seen, true)

        // brak numerka: rano w dzień roboczy — przy każdej synchronizacji, w weekend — jutro
        XCTAssertEqual(hebe.processLuckyNumber(nil, today: monday, now: STime(8, 0)), SYNC_ALWAYS)
        XCTAssertEqual(hebe.processLuckyNumber(nil, today: monday, now: STime(13, 0)), SDate(2026, 12, 8).millis)
        XCTAssertEqual(hebe.processLuckyNumber(nil, today: SDate(2026, 12, 12), now: STime(8, 0)), SDate(2026, 12, 13).millis)
        XCTAssertEqual(data.luckyNumbers.count, 1)
    }

    // MARK: Książka adresowa, nauczyciele, skrzynki

    func testAddressbook() throws {
        hebe.processAddressbook(VulcanTestEnv.list(HebeFixtures.addressbook))
        let educator = try XCTUnwrap(data.teachers[77])
        XCTAssertEqual(educator.fullName, "Anna Nowak")
        XCTAssertTrue(educator.isType(Teacher.typeTeacher))
        XCTAssertTrue(educator.isType(Teacher.typeEducator))
        XCTAssertEqual(educator.typeDescription, "3Ti")
        let council = try XCTUnwrap(data.teachers[501])
        XCTAssertTrue(council.isType(Teacher.typeParentsCouncil))
        XCTAssertEqual(council.typeDescription, "przewodnicząca")
        let student = try XCTUnwrap(data.teachers[601])
        XCTAssertTrue(student.isType(Teacher.typeStudent))
        // „Pracownik” — rola pomijana, typ z prefiksu ID
        XCTAssertTrue(try XCTUnwrap(data.teachers[602]).isType(Teacher.typeTeacher))
        XCTAssertEqual(data.teachers.count, 4)
    }

    func testAddressbook2() throws {
        data.teachers[77] = Teacher(profileId: 1, id: 77, name: "Anna", surname: "Nowak")
        hebe.processAddressbook2(VulcanTestEnv.list(HebeFixtures.addressbook2))
        let teacher = try XCTUnwrap(data.teachers[77])
        XCTAssertEqual(teacher.loginId, "t-77;P;Anna Nowak - P - (ZSE)")
        XCTAssertTrue(teacher.isType(Teacher.typeTeacher))
        let parent = try XCTUnwrap(data.teachers.values.first { $0.loginId?.hasPrefix("o-5;") == true })
        XCTAssertEqual(parent.fullName, "Jolanta Kowalczyk")
        XCTAssertTrue(parent.isType(Teacher.typeParent))
        let student = try XCTUnwrap(data.teachers.values.first { $0.loginId?.hasPrefix("u-6;") == true })
        XCTAssertTrue(student.isType(Teacher.typeStudent))
        // własna skrzynka pomijana
        XCTAssertNil(data.teachers.values.first { $0.loginId?.hasPrefix("box-jan;") == true })
        XCTAssertEqual(data.teachers.count, 3)
    }

    func testTeachers() throws {
        data.subjects[11] = Subject(profileId: 1, id: 11, longName: "Matematyka", shortName: "mat")
        hebe.processTeachers(VulcanTestEnv.list(HebeFixtures.teachers))
        let anna = try XCTUnwrap(data.teachers.values.first { $0.fullName == "Anna Nowak" })
        XCTAssertTrue(anna.subjects.contains(11))
        let informatics = try XCTUnwrap(data.subjects.values.first { $0.longName == "Informatyka" })
        XCTAssertTrue(anna.subjects.contains(informatics.id))
        XCTAssertTrue(try XCTUnwrap(data.teachers.values.first { $0.fullName == "Jerzy Dyrektorski" }).isType(Teacher.typePrincipal))
        XCTAssertTrue(try XCTUnwrap(data.teachers.values.first { $0.fullName == "Ewa Pedagogiczna" }).isType(Teacher.typePedagogue))
        XCTAssertNil(data.teachers.values.first { $0.surname == "Opisu" })
        XCTAssertEqual(data.teachers.count, 3)
    }

    func testMessageBoxes() {
        data.profile?.studentData.removeValue(forKey: "messageBoxKey")
        hebe.processMessageBoxes(VulcanTestEnv.list(HebeFixtures.messageBoxes))
        XCTAssertEqual(hebe.session.messageBoxKey, "box-jan")
        XCTAssertEqual(hebe.session.messageBoxName, "Maria Kowalska - R - (Jan Kowalski) - (ZSE)")
        // brak skrzynki z imieniem ucznia — pierwsza z listy
        data.profile?.studentNameLong = "Ktoś Inny"
        hebe.processMessageBoxes(VulcanTestEnv.list(HebeFixtures.messageBoxes))
        XCTAssertEqual(hebe.session.messageBoxKey, "box-anna")
    }

    // MARK: Wiadomości

    func testMessagesInbox() throws {
        hebe.processMessages(VulcanTestEnv.list(HebeFixtures.messagesInbox), type: Message.typeReceived)
        XCTAssertEqual(data.messages.count, 2)
        let message = data.messages[0]
        XCTAssertEqual(message.id, HebeFixtures.messageUuid1.crc32)
        XCTAssertEqual(message.type, Message.typeReceived)
        XCTAssertEqual(message.subject, "Wycieczka")
        XCTAssertEqual(message.body, "Dzień dobry,<br>zapraszam na wycieczkę.")
        XCTAssertEqual(message.addedDate, 1794735000000)
        let sender = try XCTUnwrap(data.teacher(message.senderId))
        XCTAssertEqual(sender.fullName, "Anna Nowak")
        XCTAssertEqual(sender.loginId, "t-77;P;Anna Nowak - P - (ZSE)")
        XCTAssertEqual(message.attachmentNames, ["plan.pdf:https://1drv.ms/b/s!plan"])
        XCTAssertEqual(message.attachmentSizes, [-1])
        XCTAssertTrue(message.hasAttachments)
        XCTAssertFalse(data.messages[1].hasAttachments)

        // identyfikatory potrzebne do oznaczania jako przeczytane — w pamięci podręcznej
        XCTAssertEqual(hebe.messageMeta(message.id), ["uuid": HebeFixtures.messageUuid1, "globalKey": "gk-1", "threadKey": "tk-1"])

        let recipients = data.messageRecipients.filter { $0.messageId == message.id }
        XCTAssertEqual(recipients.count, 1)
        XCTAssertEqual(recipients[0].id, -1)
        XCTAssertEqual(recipients[0].readDate, -1)

        XCTAssertEqual(metadata(.message, message.id)?.seen, false)
        XCTAssertEqual(metadata(.message, data.messages[1].id)?.seen, true)
        XCTAssertEqual(data.setSeenMetadata.count, 2)
    }

    func testMessagesSent() throws {
        data.teachers[77] = Teacher(profileId: 1, id: 77, name: "Anna", surname: "Nowak")
        hebe.processMessages(VulcanTestEnv.list(HebeFixtures.messagesSent), type: Message.typeSent)
        let message = try XCTUnwrap(data.messages.first)
        XCTAssertEqual(message.type, Message.typeSent)
        XCTAssertNil(message.senderId)
        XCTAssertEqual(data.messageRecipients.map(\.id), [77])
        XCTAssertEqual(data.messageRecipients.map(\.readDate), [1796115600000])
        XCTAssertEqual(metadata(.message, message.id)?.seen, true)
    }

    func testMessageMetaLegacyBody() {
        let meta = VulcanHebe.parseMessageMeta("[META:uuid=6e1a3c0e-1111&globalKey=gk-1&threadKey=tk-1]Treść")
        XCTAssertEqual(meta, ["uuid": "6e1a3c0e-1111", "globalKey": "gk-1", "threadKey": "tk-1"])
        XCTAssertNil(VulcanHebe.parseMessageMeta("Zwykła treść"))
        XCTAssertEqual(hebe.messageMeta(1, body: "[META:uuid=abc]x")?["uuid"], "abc")
    }

    func testMessageMetaPruned() {
        data.cache["messageMeta"] = ["123": ["uuid": "stary"]]
        hebe.processMessages(VulcanTestEnv.list(HebeFixtures.messagesInbox), type: Message.typeReceived)
        XCTAssertNil(hebe.messageMeta(123))
        XCTAssertEqual(data.cache["messageMeta"]?.objectValue?.count, 2)
    }
}
