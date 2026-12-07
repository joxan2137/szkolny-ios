//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//

import XCTest
@testable import SzkolnyKit
@testable import SzkolnyMobidziennik

// MARK: - Ogólne, pomocnicze

final class MobidziennikGeneralTests: XCTestCase {
    func testLoginType() {
        XCTAssertEqual(MobidziennikEdziennik.loginType, .mobidziennik)
        let mode = try! XCTUnwrap(MobidziennikEdziennik.loginModes.first)
        XCTAssertEqual(mode.mode, .mobidziennikWeb)
        XCTAssertEqual(Set(mode.fields.map(\.key)), ["serverName", "username", "password"])
        for field in mode.fields {
            if let regex = field.validationRegex {
                XCTAssertNotNil(try? NSRegularExpression(pattern: regex), field.key)
            }
        }
        XCTAssertTrue("szkola".matches(mode.fields[0].validationRegex!))
        XCTAssertTrue("https://szkola.mobidziennik.pl/".matches(mode.fields[0].validationRegex!))
    }

    func testRegexesCompile() {
        for pattern in MobiRegex.all {
            XCTAssertNoThrow(try NSRegularExpression(pattern: pattern), pattern)
        }
    }

    func testServerNameNormalization() {
        XCTAssertEqual(MobidziennikData.normalizeServerName("szkola"), "szkola")
        XCTAssertEqual(MobidziennikData.normalizeServerName(" Szkola "), "szkola")
        XCTAssertEqual(MobidziennikData.normalizeServerName("https://szkola.mobidziennik.pl/dziennik"), "szkola")
        XCTAssertEqual(MobidziennikData.normalizeServerName("szkola.mobidziennik.pl"), "szkola")
    }

    func testDateHelpers() {
        XCTAssertEqual(MobiParse.date("20240902"), SDate(2024, 9, 2))
        XCTAssertEqual(MobiParse.date("202409021230"), SDate(2024, 9, 2))
        XCTAssertEqual(MobiParse.date("2024-09-02"), SDate(2024, 9, 2))
        XCTAssertNil(MobiParse.date("abc"))
        XCTAssertEqual(MobiParse.time("202409021230"), STime(12, 30))
        XCTAssertEqual(MobiParse.time(""), STime(0, 0))
        XCTAssertEqual(MobiParse.dateTimeMillis("20240901120000"), SDate(2024, 9, 1).combine(with: STime(12, 0)))
        XCTAssertEqual(MobiParse.isoHmMillis("2025-02-05 10:15"), SDate(2025, 2, 5).combine(with: STime(10, 15)))
        XCTAssertEqual(MobiParse.monthFromName("października"), 10)
        XCTAssertEqual(MobiParse.monthFromName("???"), 1)

        let today = SDate(2025, 3, 10)
        let (d1, t1) = MobiParse.parseDateTime("pt, 4 lut, 09:11", today: today)
        XCTAssertEqual(d1, SDate(2025, 2, 4))
        XCTAssertEqual(t1, STime(9, 11))
        let (d2, _) = MobiParse.parseDateTime("pn, 23 paź, 10:00", today: today)
        XCTAssertEqual(d2.month, 10)
        let (d3, t3) = MobiParse.parseDateTime("dzisiaj, 08:15", today: today)
        XCTAssertEqual(d3, today)
        XCTAssertEqual(t3, STime(8, 15))
    }

    func testHashes() {
        // wartości zgodne z Javą (`"hello".hashCode()`)
        XCTAssertEqual(MobiParse.javaHashCode("hello"), 99162322)
        XCTAssertEqual(MobiParse.javaHashCode("ąę"), 261 * 31 + 281)
        XCTAssertEqual(MobiParse.javaHashCode(""), 0)
        // crc16 jest deterministyczne i w zakresie 32768…98303
        let c = MobiParse.crc16("Dzień sportu")
        XCTAssertEqual(c, MobiParse.crc16("Dzień sportu"))
        XCTAssertTrue((32768...98303).contains(c))
        XCTAssertNotEqual(c, MobiParse.crc16("Dzień sportu!"))
    }

    func testEndpointSelection() {
        typealias E = MobidziennikEndpoint
        let data = Fixtures.syncData()
        let all = MobidziennikEdziennik.endpoints(for: [], data: data)
        XCTAssertEqual(all, [E.apiMain, E.webMessagesInbox, E.webMessagesSent, E.webMessagesAll, E.webCalendar,
                             E.webGrades, E.webAttendance, E.webAccountEmail, E.webTimetable])

        let inbox = MobidziennikEdziennik.endpoints(for: [.messagesInbox], data: data)
        XCTAssertEqual(inbox, [E.apiMain, E.webMessagesInbox, E.webMessagesAll, E.webAccountEmail])

        // liczniki: wyszukiwarka co 7 dni, e-mail co 7 dni
        data.setSyncNext(E.webMessagesAll, syncIn: 7 * MobidziennikConst.day)
        data.setSyncNext(E.webAccountEmail, syncIn: 7 * MobidziennikConst.day)
        XCTAssertEqual(MobidziennikEdziennik.endpoints(for: [.messagesInbox], data: data), [E.apiMain, E.webMessagesInbox])

        // API 2 (push) — tylko na wyraźne żądanie i przy znanym adresie e-mail
        XCTAssertFalse(MobidziennikEdziennik.endpoints(for: [.pushConfig], data: data).contains(E.api2Main))
        data.profile?.putStudentData("email", "jan@example.com")
        XCTAssertTrue(MobidziennikEdziennik.endpoints(for: [.pushConfig], data: data).contains(E.api2Main))
        XCTAssertFalse(MobidziennikEdziennik.endpoints(for: [], data: data).contains(E.api2Main))
    }
}

// MARK: - Logowanie

final class MobidziennikLoginTests: XCTestCase {
    func testLoginSuccessStoresSession() throws {
        let data = Fixtures.syncData()
        let mobi = MobidziennikData(data)
        let sessionName = String(repeating: "a1b2", count: 10)
        data.http.cookies.set(Cookie(name: sessionName, value: "sesja123", domain: "szkola.mobidziennik.pl"))
        data.http.cookies.set(Cookie(name: "SERVERID", value: "web3", domain: "szkola.mobidziennik.pl"))
        data.http.cookies.set(Cookie(name: "inne", value: "x", domain: "szkola.mobidziennik.pl"))
        XCTAssertFalse(mobi.isWebLoginValid)

        try mobi.handleLoginResponse("ok\n", response: nil)
        XCTAssertEqual(mobi.webSessionKey, sessionName)
        XCTAssertEqual(mobi.webSessionValue, "sesja123")
        XCTAssertEqual(mobi.webServerId, "web3")
        XCTAssertTrue(mobi.isWebLoginValid)
        XCTAssertEqual(data.loginStore.getLoginData("sessionID"), "sesja123")
        mobi.invalidateWebSession()
        XCTAssertFalse(mobi.isWebLoginValid)
    }

    func testLoginWithoutSessionCookie() {
        let mobi = MobidziennikData(Fixtures.syncData())
        XCTAssertThrowsError(try mobi.handleLoginResponse("ok", response: nil)) { error in
            XCTAssertEqual((error as? ApiError)?.code, .mobidziennikWebNoSessionId)
        }
    }

    func testLoginErrors() {
        let mobi = MobidziennikData(Fixtures.syncData())
        let cases: [(String, ErrorCode)] = [
            ("Nie jestes zalogowany", .loginInvalidCredentials),
            ("ifun", .mobidziennikWebInvalidDevice),
            ("stare haslo", .mobidziennikWebOldPassword),
            ("Archiwum", .mobidziennikWebArchived),
            ("Trwają prace techniczne lub pojawił się jakiś problem", .maintenance),
            ("<html>Uuuups... nieprawidłowy adres strony</html>", .mobidziennikWebInvalidAddress),
            ("<p>Trwa przerwa techniczna</p>", .maintenance),
            ("coś innego", .mobidziennikWebLoginOther),
        ]
        for (text, code) in cases {
            XCTAssertThrowsError(try mobi.handleLoginResponse(text, response: nil), text) { error in
                XCTAssertEqual((error as? ApiError)?.code, code, text)
                XCTAssertNotNil((error as? ApiError)?.message)
            }
        }
        XCTAssertTrue(MobidziennikErrors.isFatal(ApiError(.mobidziennikWebArchived)))
        XCTAssertFalse(MobidziennikErrors.isFatal(ApiError(.invalidResponse)))
    }

    func testAccessDeniedDetection() {
        XCTAssertTrue(MobidziennikData.isAccessDenied("Nie jestes zalogowany"))
        XCTAssertTrue(MobidziennikData.isAccessDenied("<form><a id=\"przypomnij_haslo_email\">x</a></form>"))
        XCTAssertFalse(MobidziennikData.isAccessDenied("<html>ok</html>"))
    }

    func testApi2Errors() throws {
        XCTAssertNoThrow(try MobidziennikData.checkApi2Error(["email": "a@b.pl", "id_global": "123"], response: nil, tag: "t"))
        XCTAssertThrowsError(try MobidziennikData.checkApi2Error(["error": ["type": "LOGIN_ERROR"]], response: nil, tag: "t")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .mobidziennikApi2InvalidLogin)
        }
        XCTAssertThrowsError(try MobidziennikData.checkApi2Error(["error": ["message": "x"]], response: nil, tag: "t")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .mobidziennikApi2Other)
        }
        let mobi = MobidziennikData(Fixtures.syncData())
        let device = try JSON.parse(mobi.api2Device)
        XCTAssertEqual(device.getString("uuid"), mobi.deviceId)
        XCTAssertEqual(mobi.deviceId.count, 16)
    }
}

// MARK: - Pierwsze logowanie i zrzut bazy

final class MobidziennikApiTests: XCTestCase {
    func testFirstLoginParentAccount() throws {
        let data = SyncData(profile: nil, loginStore: LoginStore(id: 5, type: .mobidziennik, mode: .mobidziennikWeb, data: [
            "serverName": "https://szkola.mobidziennik.pl", "username": "MWis", "password": "x",
        ]), http: HTTPClient(), existing: nil)
        let profiles = MobidziennikData(data).parseFirstLogin(Fixtures.apiDump)
        XCTAssertEqual(profiles.count, 2)
        let jan = profiles[0]
        XCTAssertEqual(jan.studentNameLong, "Jan Kowalski")
        XCTAssertEqual(jan.studentNameShort, "Jan K.")
        XCTAssertEqual(jan.name, "Jan Kowalski")
        XCTAssertEqual(jan.accountName, "Maria Wiśniewska")
        XCTAssertEqual(jan.getStudentData("studentId", default: 0), 100)
        XCTAssertEqual(jan.loginStoreType, .mobidziennik)
        XCTAssertEqual(jan.loginStoreId, 5)
        XCTAssertEqual(jan.dateSemester1Start, SDate(2024, 9, 2))
        XCTAssertEqual(jan.dateSemester2Start, SDate(2025, 1, 20))
        XCTAssertEqual(jan.dateYearEnd, SDate(2025, 6, 27))
        XCTAssertEqual(jan.studentSchoolYearStart, 2024)
        XCTAssertEqual(jan.userCode, "szkola:mwis:100")
        XCTAssertEqual(profiles[1].studentNameLong, "Ola Kowalska")
        XCTAssertEqual(profiles[1].getStudentData("studentId", default: 0), 101)
        XCTAssertNotEqual(profiles[0].id, profiles[1].id)
    }

    func testFirstLoginStudentAccount() {
        let data = Fixtures.syncData()
        data.profile = nil
        let profiles = MobidziennikData(data).parseFirstLogin(Fixtures.apiDumpStudentAccount)
        XCTAssertEqual(profiles.count, 1)
        XCTAssertNil(profiles[0].accountName)
        XCTAssertFalse(profiles[0].isParent)
    }

    func testInvalidDump() {
        let mobi = MobidziennikData(Fixtures.syncData())
        XCTAssertThrowsError(try mobi.parseApi("<html>błąd</html>")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .mobidziennikWebInvalidResponse)
        }
    }

    func testDictionaries() throws {
        let data = Fixtures.syncData()
        data.teachers[10] = {
            var t = Teacher(profileId: 1, id: 10, name: "Jan", surname: "Kowalski", loginId: "n10")
            t.setTeacherType(Teacher.typeEducator)
            return t
        }()
        let mobi = MobidziennikData(data)
        try mobi.parseApi(Fixtures.apiDump)

        // nauczyciele — tylko pracownicy (`*`); dane z listy odbiorców zachowane
        XCTAssertEqual(Set(data.teachers.keys), [10, 11])
        XCTAssertEqual(data.teachers[10]?.fullName, "Jan Kowalski")
        XCTAssertEqual(data.teachers[10]?.loginId, "n10")
        XCTAssertTrue(data.teachers[10]?.isType(Teacher.typeEducator) == true)
        XCTAssertEqual(data.teachers[11]?.fullNameLastFirst, "Nowak Anna")

        XCTAssertEqual(data.subjects[1]?.longName, "Matematyka")
        XCTAssertEqual(data.subjects[2]?.shortName, "pol")

        XCTAssertEqual(data.teams[50]?.name, "1A")
        XCTAssertEqual(data.teams[50]?.type, Team.typeClass)
        XCTAssertEqual(data.teams[50]?.code, "szkola:1A")
        XCTAssertEqual(data.teams[50]?.teacherId, 10)
        XCTAssertEqual(data.teams[51]?.name, "1A gr1")
        XCTAssertEqual(mobi.classTeamId, 50)
        XCTAssertEqual(mobi.teamClassId, 50)
        XCTAssertEqual(data.profile?.studentNumber, 7)
        XCTAssertEqual(data.profile?.studentClassName, "1A")

        XCTAssertEqual(data.profile?.dateSemester2Start, SDate(2025, 1, 20))
        XCTAssertEqual(data.profile?.dateYearEnd, SDate(2025, 6, 27))

        let category = try XCTUnwrap(data.gradeCategory(300, type: GradeCategory.typeNormal))
        XCTAssertEqual(category.weight, 3)
        XCTAssertEqual(category.text, "Sprawdzian")
        XCTAssertEqual(category.color, Colors.argb(0xff0000))
        XCTAssertEqual(category.columns, ["Funkcje", "Równania"])
        XCTAssertNil(data.gradeCategory(301, type: GradeCategory.typeNormal))
    }

    func testGradesNoticesEvents() throws {
        let data = Fixtures.syncData()
        try MobidziennikData(data).parseApi(Fixtures.apiDump)

        // oceny — tylko ucznia 100
        XCTAssertEqual(data.grades.map(\.id).sorted(), [600, 602, 603, 604])
        let g600 = try XCTUnwrap(data.grades.first { $0.id == 600 })
        XCTAssertEqual(g600.name, "5")
        XCTAssertEqual(g600.value, 5)
        XCTAssertEqual(g600.weight, 3)
        XCTAssertEqual(g600.category, "Sprawdzian")
        XCTAssertEqual(g600.description, "Równania")
        XCTAssertEqual(g600.color, Colors.argb(0xff0000))
        XCTAssertEqual(g600.teacherId, 10)
        XCTAssertEqual(g600.subjectId, 1)
        XCTAssertEqual(g600.type, Grade.typeNormal)
        XCTAssertEqual(data.grades.first { $0.id == 602 }?.weight, 0) // wartość 0 → waga 0
        XCTAssertEqual(data.grades.first { $0.id == 603 }?.type, Grade.typeSemester1Final)
        XCTAssertEqual(data.grades.first { $0.id == 604 }?.type, Grade.typeSemester2Proposed)
        XCTAssertEqual(data.grades.first { $0.id == 604 }?.semester, 2)
        XCTAssertEqual(data.toRemove.filter { if case .grades = $0 { return true } else { return false } }.count, 7)

        // uwagi
        XCTAssertEqual(data.notices.map(\.id), [400, 402])
        XCTAssertEqual(data.notices[0].type, Notice.typePositive)
        XCTAssertEqual(data.notices[1].type, Notice.typeNegative)
        XCTAssertEqual(data.notices[0].addedDate, SDate(2024, 10, 10).millis)
        XCTAssertEqual(data.notices[0].teacherId, 10)

        // wydarzenia
        let exam = try XCTUnwrap(data.events.first { $0.id == 700 })
        XCTAssertEqual(exam.type, Event.typeExam)
        XCTAssertEqual(exam.topic, "Funkcje liniowe")
        XCTAssertEqual(exam.date, SDate(2024, 9, 10))
        XCTAssertEqual(exam.time, STime(8, 0))
        XCTAssertEqual(exam.addedDate, SDate(2024, 9, 1).combine(with: STime(12, 0)))
        XCTAssertEqual(data.events.first { $0.id == 701 }?.type, Event.typeShortQuiz)
        XCTAssertEqual(data.events.first { $0.id == 701 }?.topic, "Słówka")
        XCTAssertEqual(data.events.first { $0.id == 703 }?.type, Event.typeDefault)
        XCTAssertNil(data.events.first { $0.id == 702 }) // nieznany zespół

        // zadania domowe
        let hw = try XCTUnwrap(data.events.first { $0.id == 800 })
        XCTAssertEqual(hw.type, Event.typeHomework)
        XCTAssertEqual(hw.topic, "Zadania 1-5\nstr. 20")
        XCTAssertEqual(hw.subjectId, 1)
        XCTAssertEqual(hw.teacherId, 10)
        XCTAssertNil(hw.homeworkBody)
        XCTAssertNil(data.events.first { $0.id == 801 })

        XCTAssertTrue(data.metadata.contains { $0.thingType == .homework && $0.thingId == 800 && !$0.seen })
        XCTAssertTrue(data.metadata.contains { $0.thingType == .grade && $0.thingId == 600 && !$0.notified })
    }

    func testGradeDetailsKeptFromExisting() throws {
        var existing = ProfileData(profileId: 1)
        var old = Grade(profileId: 1, id: 600, name: "5", type: Grade.typeNormal, value: 5, weight: 3, color: 123,
                        category: nil, description: nil, comment: nil, semester: 1, teacherId: 10, subjectId: 1,
                        addedDate: 1_700_000_000_000)
        old.classAverage = 3.5
        existing.grades = [old]
        let data = Fixtures.syncData(existing: existing)
        try MobidziennikData(data).parseApi(Fixtures.apiDump)
        let g = try XCTUnwrap(data.grades.first { $0.id == 600 })
        XCTAssertEqual(g.addedDate, 1_700_000_000_000)
        XCTAssertEqual(g.classAverage, 3.5)
        XCTAssertEqual(g.color, 123)
    }

    func testTimetable() throws {
        let data = Fixtures.syncData()
        let mobi = MobidziennikData(data)
        try mobi.parseApi(Fixtures.apiDump)
        data.lessons = []
        data.toRemove = []
        data.metadata = []
        let today = SDate(2024, 9, 4) // środa
        mobi.parseTimetable(MobidziennikData.splitTables(Fixtures.apiDump)[24], today: today)

        XCTAssertEqual(data.toRemove, [.timetableBetween(today, SDate(2024, 9, 15), isExtra: false)])
        let lessons = data.lessons.filter { $0.type != Lesson.typeNoLessons }
        XCTAssertEqual(lessons.count, 5)
        let noLessons = data.lessons.filter { $0.type == Lesson.typeNoLessons }.compactMap(\.date)
        XCTAssertEqual(noLessons.count, 12 - 3)
        XCTAssertFalse(noLessons.contains(SDate(2024, 9, 5)))
        XCTAssertTrue(noLessons.contains(SDate(2024, 9, 7)))

        let math = try XCTUnwrap(lessons.first { $0.date == SDate(2024, 9, 4) && $0.lessonNumber == 1 })
        XCTAssertEqual(math.type, Lesson.typeNormal)
        XCTAssertEqual(math.subjectId, 1)
        XCTAssertEqual(math.teacherId, 10)
        XCTAssertEqual(math.teamId, 50)
        XCTAssertEqual(math.classroom, "12")
        XCTAssertEqual(math.startTime, STime(8, 0))
        XCTAssertEqual(math.endTime, STime(8, 45))
        XCTAssertEqual(math.id, math.buildId())

        let cancelled = try XCTUnwrap(lessons.first { $0.type == Lesson.typeCancelled })
        XCTAssertEqual(cancelled.oldDate, SDate(2024, 9, 5))
        XCTAssertEqual(cancelled.oldLessonNumber, 1)
        XCTAssertNil(cancelled.date)
        XCTAssertEqual(cancelled.oldSubjectId, 1)

        let change = try XCTUnwrap(lessons.first { $0.type == Lesson.typeChange })
        XCTAssertEqual(change.lessonNumber, 2)
        XCTAssertEqual(change.subjectId, 2)
        XCTAssertEqual(change.teacherId, 10)

        XCTAssertEqual(data.lessonRanges[1]?.startTime, STime(8, 0))
        XCTAssertEqual(data.lessonRanges[2]?.endTime, STime(9, 40))
        XCTAssertEqual(data.metadata.filter { $0.thingType == .lessonChange }.count, 2)
        XCTAssertEqual(Set(lessons.map(\.id)).count, 5)
    }

    /// Scalenie wyników z zapisanymi danymi (`ProfileData.apply`) nie gubi danych.
    func testApplyToProfileData() throws {
        let data = Fixtures.syncData()
        try MobidziennikData(data).parseApi(Fixtures.apiDump)
        var stored = ProfileData(profileId: 1)
        stored.apply(data)
        XCTAssertEqual(stored.grades.count, 4)
        XCTAssertEqual(stored.notices.count, 2)
        XCTAssertEqual(stored.teams.count, 3)
        XCTAssertEqual(stored.events.filter { $0.type == Event.typeHomework }.count, 1)
        XCTAssertFalse(stored.lessons.isEmpty)
    }
}

// MARK: - Wiadomości

final class MobidziennikMessagesTests: XCTestCase {
    func testInbox() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        try mobi.parseMessagesInbox(Fixtures.messagesInbox, today: SDate(2025, 3, 10))
        XCTAssertEqual(data.messages.map(\.id), [1001, 1000])
        let m1 = data.messages[0]
        XCTAssertEqual(m1.subject, "Wycieczka klasowa")
        XCTAssertEqual(m1.type, Message.typeReceived)
        XCTAssertEqual(m1.senderId, 10)
        XCTAssertTrue(m1.hasAttachments)
        XCTAssertEqual(m1.addedDate, SDate(2025, 2, 4).combine(with: STime(9, 11)))
        let m2 = data.messages[1]
        XCTAssertEqual(m2.senderId, 11)
        XCTAssertFalse(m2.hasAttachments)
        // grudzień po lutym → poprzedni rok
        XCTAssertEqual(m2.addedDate, SDate(2024, 12, 18).combine(with: STime(14, 5)))

        XCTAssertEqual(data.setSeenMetadata.first { $0.thingId == 1001 }?.seen, false)
        XCTAssertEqual(data.setSeenMetadata.first { $0.thingId == 1000 }?.seen, true)
        XCTAssertEqual(data.metadata.first { $0.thingId == 1001 }?.notified, false)
        XCTAssertEqual(data.messageRecipientsIgnore.count, 2)

        // po scaleniu: nowa nieprzeczytana wiadomość → powiadomienie
        var stored = ProfileData(profileId: 1)
        let newMeta = stored.apply(data)
        XCTAssertTrue(newMeta.contains { $0.thingType == .message && $0.thingId == 1001 })
        XCTAssertFalse(stored.isSeen(.message, 1001))
        XCTAssertTrue(stored.isSeen(.message, 1000))
    }

    func testInboxEmpty() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        try mobi.parseMessagesInbox("<p>Brak wiadomości odebranych.</p>")
        XCTAssertTrue(data.messages.isEmpty)
    }

    func testSent() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        try mobi.parseMessagesSent(Fixtures.messagesSent, today: SDate(2025, 3, 10))
        XCTAssertEqual(data.messages.map(\.id), [2001, 2000])
        XCTAssertEqual(data.messages[0].type, Message.typeSent)
        XCTAssertEqual(data.messages[0].subject, "Pytanie o sprawdzian")
        XCTAssertTrue(data.messages[0].hasAttachments)
        XCTAssertEqual(data.messages[0].addedDate, SDate(2025, 3, 3).combine(with: STime(10, 0)))
        XCTAssertEqual(data.messages[1].addedDate, SDate(2024, 11, 5).combine(with: STime(8, 0)))
        let r = data.messageRecipientsIgnore.filter { $0.messageId == 2001 }
        XCTAssertEqual(Set(r.map(\.id)), [10, 11])
        XCTAssertTrue(r.allSatisfy { $0.readDate == -1 }) // 1/2 przeczytało
        XCTAssertEqual(data.messageRecipientsIgnore.first { $0.messageId == 2000 }?.readDate, 1)
    }

    func testAll() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        try mobi.parseMessagesAll(Fixtures.messagesAll)
        XCTAssertEqual(data.messages.map(\.id), [3001, 3000])
        XCTAssertEqual(data.messages[0].type, Message.typeSent)
        XCTAssertNil(data.messages[0].senderId)
        XCTAssertEqual(data.messages[0].addedDate, SDate(2025, 2, 5).combine(with: STime(10, 15)))
        XCTAssertEqual(data.messages[1].type, Message.typeReceived)
        XCTAssertEqual(data.messages[1].senderId, 11)
        XCTAssertEqual(data.messages[1].subject, "Ogłoszenie")
        XCTAssertEqual(Set(data.messageRecipientsIgnore.filter { $0.messageId == 3001 }.map(\.id)), [10, 11])
        XCTAssertTrue(data.metadata.allSatisfy { $0.seen && $0.notified })
    }

    func testGetReceivedMessage() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        let original = Message(profileId: 1, id: 1001, type: Message.typeReceived, subject: "Wycieczka klasowa", body: nil, senderId: 10)
        try mobi.parseMessage(Fixtures.messageReceived, message: original)
        let message = try XCTUnwrap(data.messages.first)
        XCTAssertTrue(data.messageListReplace)
        XCTAssertEqual(message.body?.replacingOccurrences(of: "\n", with: "").trimmingCharacters(in: .whitespaces),
                       "<p>Treść <b>wiadomości</b></p>")
        XCTAssertEqual(message.senderId, 10)
        XCTAssertEqual(message.attachmentIds, [555, 556])
        XCTAssertEqual(message.attachmentNames, ["regulamin.pdf", "zgoda & podpis.docx"])
        XCTAssertEqual(message.attachmentSizes?[0], Int64(1.5 * 1024 * 1024))
        XCTAssertEqual(message.attachmentSizes?[1], -1)
        let recipient = try XCTUnwrap(data.messageRecipients.first)
        XCTAssertEqual(recipient.id, -1)
        XCTAssertEqual(recipient.readDate, SDate(2025, 2, 7).combine(with: STime(12, 34, 56)))
        XCTAssertEqual(data.setSeenMetadata.first?.seen, true)
    }

    func testGetSentMessage() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        let original = Message(profileId: 1, id: 2001, type: Message.typeSent, subject: "Pytanie", body: nil, senderId: 99)
        try mobi.parseMessage(Fixtures.messageSent, message: original)
        let message = try XCTUnwrap(data.messages.first)
        XCTAssertNil(message.senderId)
        XCTAssertEqual(message.body?.trimmingCharacters(in: .whitespacesAndNewlines), "<p>Dzień dobry</p>")
        XCTAssertEqual(data.messageRecipients.count, 2)
        XCTAssertEqual(data.messageRecipients[0].id, 10)
        XCTAssertEqual(data.messageRecipients[0].readDate, SDate(2025, 3, 5).combine(with: STime(12, 0)))
        XCTAssertEqual(data.messageRecipients[1].id, 11)
        XCTAssertEqual(data.messageRecipients[1].readDate, 0)
    }

    func testRecipientList() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        try mobi.parseRecipientList(Fixtures.recipients)
        let jan = try XCTUnwrap(data.teachers[10])
        XCTAssertEqual(jan.loginId, "n10")
        XCTAssertTrue(jan.isType(Teacher.typeTeacher))
        XCTAssertEqual(jan.fullName, "Jan Kowalski")

        let anna = try XCTUnwrap(data.teachers[11])
        XCTAssertTrue(anna.isType(Teacher.typeEducator))
        XCTAssertEqual(anna.typeDescription, "Wychowawca klasy 1A")

        let ewa = try XCTUnwrap(data.teachers[12])
        XCTAssertEqual(ewa.name, "Ewa")
        XCTAssertEqual(ewa.surname, "Zielińska")
        XCTAssertEqual(ewa.loginId, "n12")

        let secretariat = try XCTUnwrap(data.teachers[20])
        XCTAssertTrue(secretariat.isType(Teacher.typeSecretariat))
        XCTAssertEqual(secretariat.loginId, "s20")
    }
}

// MARK: - Pozostałe strony WWW

final class MobidziennikWebTests: XCTestCase {
    func testCalendar() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        try mobi.parseCalendar(Fixtures.calendar)
        XCTAssertEqual(data.events.count, 2)
        let exam = try XCTUnwrap(data.events.first { $0.id == 900 })
        XCTAssertEqual(exam.type, Event.typeExam)
        XCTAssertEqual(exam.topic, "Sprawdzian z matematyki\nRozdział 1")
        XCTAssertEqual(exam.date, SDate(2024, 9, 20))
        XCTAssertEqual(exam.teamId, 50)
        XCTAssertFalse(exam.isDownloaded)
        let sport = try XCTUnwrap(data.events.first { $0.type == Event.typeClassEvent })
        XCTAssertEqual(sport.id, Int64(MobiParse.crc16("Dzień sportu")))
        XCTAssertEqual(sport.topic, "Dzień sportu")
    }

    func testWebGrades() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        try mobi.parseApi(Fixtures.apiDump) // oceny ze zrzutu
        try mobi.parseWebGrades(Fixtures.webGrades)

        // ocena ze zrzutu — uzupełnione szczegóły
        let g600 = try XCTUnwrap(data.grades.first { $0.id == 600 })
        XCTAssertEqual(g600.classAverage, 4.25)
        XCTAssertEqual(g600.addedDate, SDate(2024, 10, 1).combine(with: STime(12, 34, 56)))
        XCTAssertEqual(g600.color, Colors.argb(0x2196f3))
        XCTAssertEqual(g600.weight, 3)

        // ocena nieliczona do średniej — tylko na stronie
        let g650 = try XCTUnwrap(data.grades.first { $0.id == 650 })
        XCTAssertEqual(g650.name, "+")
        XCTAssertEqual(g650.value, 0.5)
        XCTAssertEqual(g650.weight, 0)
        XCTAssertEqual(g650.category, "Aktywność")
        XCTAssertEqual(g650.description, "NLDŚR, Praca na lekcji\nBrawo")
        XCTAssertEqual(g650.color, Colors.argb(0x4caf50))
        XCTAssertEqual(g650.teacherId, 10)
        XCTAssertEqual(g650.subjectId, 1)
        XCTAssertEqual(g650.semester, 1)
        XCTAssertNil(g650.classAverage)
        XCTAssertEqual(g650.addedDate, SDate(2024, 10, 2).combine(with: STime(8, 0)))
        XCTAssertEqual(data.grades.filter { $0.id == 650 }.count, 1)
    }

    func testWebGradesUpdateStoredGrade() throws {
        var existing = ProfileData(profileId: 1)
        existing.grades = [Grade(profileId: 1, id: 600, name: "5", type: Grade.typeNormal, value: 5, weight: 3, color: -1,
                                 category: nil, description: nil, comment: nil, semester: 1, teacherId: 10, subjectId: 1)]
        let data = Fixtures.syncData(existing: existing)
        try MobidziennikData(data).parseWebGrades(Fixtures.webGrades)
        XCTAssertEqual(data.grades.first { $0.id == 600 }?.classAverage, 4.25)
    }

    func testAttendance() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        mobi.parseAttendance(Fixtures.attendance)
        XCTAssertEqual(data.attendances.count, 3)

        let present = try XCTUnwrap(data.attendances.first { $0.date == SDate(2024, 9, 2) })
        XCTAssertEqual(present.baseType, Attendance.typePresent)
        XCTAssertEqual(present.typeSymbol, ".")
        XCTAssertEqual(present.typeName, "obecność")
        XCTAssertEqual(present.typeShort, "ob")
        XCTAssertEqual(present.startTime, STime(8, 0))
        XCTAssertEqual(present.subjectId, 1)
        XCTAssertEqual(present.teacherId, 10)
        XCTAssertEqual(present.lessonTopic, "Funkcje liniowe")

        let tuesday = data.attendances.filter { $0.date == SDate(2024, 9, 3) }
        XCTAssertEqual(tuesday.count, 2)
        XCTAssertTrue(tuesday.allSatisfy { $0.baseType == Attendance.typeAbsent && $0.typeSymbol == "en" })
        XCTAssertEqual(tuesday[0].typeShort, "en")
        XCTAssertEqual(tuesday[0].typeColor, Colors.argb(0xec407a))
        XCTAssertEqual(tuesday[0].typeName, "nieobecność na e-lekcji")
        XCTAssertEqual(tuesday.map(\.subjectId), [1, 2])
        XCTAssertNotEqual(tuesday[0].id, tuesday[1].id)
        XCTAssertNotEqual(tuesday[0].id, present.id)

        // metadane tylko dla nieobecności
        XCTAssertEqual(data.metadata.filter { $0.thingType == .attendance }.count, 2)

        // deterministyczne ID
        let (data2, mobi2) = try Fixtures.syncDataWithDictionaries()
        mobi2.parseAttendance(Fixtures.attendance)
        XCTAssertEqual(data2.attendances.map(\.id), data.attendances.map(\.id))
    }

    func testWebTimetable() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        try mobi.parseWebTimetable(Fixtures.timetable, startDate: SDate(2024, 9, 2), isExtra: false, today: SDate(2024, 10, 1))
        let lessons = data.lessons.filter { $0.type != Lesson.typeNoLessons }
        XCTAssertEqual(lessons.count, 3)

        let math = try XCTUnwrap(lessons.first { $0.date == SDate(2024, 9, 2) })
        XCTAssertEqual(math.type, Lesson.typeNormal)
        XCTAssertEqual(math.subjectId, 1)
        XCTAssertEqual(math.teacherId, 10)
        XCTAssertEqual(math.teamId, 50)
        XCTAssertEqual(math.classroom, "12")
        XCTAssertEqual(math.lessonNumber, 1)
        XCTAssertEqual(math.startTime, STime(8, 0))
        XCTAssertEqual(math.endTime, STime(8, 45))
        XCTAssertFalse(math.isExtra)

        let change = try XCTUnwrap(lessons.first { $0.type == Lesson.typeChange })
        XCTAssertEqual(change.date, SDate(2024, 9, 3))
        XCTAssertEqual(change.subjectId, 2)
        XCTAssertEqual(change.teacherId, 11)
        XCTAssertEqual(change.classroom, "14")
        XCTAssertEqual(change.lessonNumber, 2)
        XCTAssertEqual(change.startTime, STime(8, 55))
        XCTAssertEqual(change.endTime, STime(9, 40))

        let cancelled = try XCTUnwrap(lessons.first { $0.type == Lesson.typeCancelled })
        XCTAssertEqual(cancelled.oldDate, SDate(2024, 9, 4))
        XCTAssertEqual(cancelled.oldSubjectId, 1)
        XCTAssertEqual(cancelled.oldTeamId, 50)
        XCTAssertNil(cancelled.date)

        let noLessons = data.lessons.filter { $0.type == Lesson.typeNoLessons }.compactMap(\.date)
        XCTAssertEqual(Set(noLessons), [SDate(2024, 9, 5), SDate(2024, 9, 6), SDate(2024, 9, 7), SDate(2024, 9, 8)])
        XCTAssertEqual(data.toRemove, [.timetableBetween(SDate(2024, 9, 2), SDate(2024, 9, 8), isExtra: false)])

        // zajęcia pozalekcyjne — bez znaczników „brak lekcji”
        let (extraData, extraMobi) = try Fixtures.syncDataWithDictionaries()
        try extraMobi.parseWebTimetable(Fixtures.timetable, startDate: SDate(2024, 9, 2), isExtra: true)
        XCTAssertEqual(extraData.lessons.count, 3)
        XCTAssertTrue(extraData.lessons.allSatisfy(\.isExtra))
    }

    func testTimetableItemHeuristics() {
        let parsed = MobidziennikTimetableParser.parseItems(["Fizyka", "2B", "Wiśniewski Piotr", "11:00 - 11:45", "%fiz%", "s. 5 (5)"])
        XCTAssertEqual(parsed.subject, "Fizyka")
        XCTAssertEqual(parsed.classroom, "5")
        XCTAssertNil(parsed.type)
        XCTAssertEqual(MobidziennikTimetableParser.stringToDate("2 września 2024"), SDate(2024, 9, 2))
        XCTAssertNil(MobidziennikTimetableParser.stringToDate("Pn"))
    }

    func testLuckyNumber() {
        let data = Fixtures.syncData(empty: true)
        let mobi = MobidziennikData(data)
        let today = SDate(2024, 10, 1)
        mobi.extractLuckyNumber(Fixtures.luckyNumberPage, today: today)
        mobi.extractLuckyNumber(Fixtures.luckyNumberPage, today: today)
        XCTAssertEqual(data.luckyNumbers, [LuckyNumber(profileId: 1, date: today, number: 7)])
        XCTAssertEqual(data.metadata.filter { $0.thingType == .luckyNumber }.count, 1)
        mobi.extractLuckyNumber("<html></html>")
        XCTAssertEqual(data.luckyNumbers.count, 1)
    }

    func testAccountEmail() {
        let data = Fixtures.syncData()
        let mobi = MobidziennikData(data)
        XCTAssertEqual(mobi.parseAccountEmail(Fixtures.accountProfile), "jan.kowalski@example.com")
        XCTAssertEqual(data.profile?.getStudentData("email"), "jan.kowalski@example.com")
        XCTAssertNil(mobi.parseAccountEmail("<input name=\"email\" value=\"\" />"))
    }

    func testHomeworkDetails() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        let hw = Event(profileId: 1, id: 800, date: SDate(2024, 9, 10), time: nil, topic: "Zadania", color: nil,
                       type: Event.typeHomework, teacherId: 10, subjectId: 1, teamId: 50)
        mobi.parseHomework(Fixtures.homeworkDetails, event: hw)
        let event = try XCTUnwrap(data.events.first)
        XCTAssertTrue(data.eventListReplace)
        XCTAssertEqual(event.attachmentIds, [901])
        XCTAssertEqual(event.attachmentNames, ["karta_pracy.pdf"])
        XCTAssertEqual(event.homeworkBody, "")
        XCTAssertTrue(event.isDownloaded)
        XCTAssertEqual(event.addedDate, SDate(2024, 9, 3).combine(with: STime(12, 34, 56)))
    }

    func testCalendarEventDetails() throws {
        let (data, mobi) = try Fixtures.syncDataWithDictionaries()
        var ev = Event(profileId: 1, id: 900, date: SDate(2024, 9, 20), time: nil, topic: "Wycieczka", color: nil,
                       type: Event.typeExcursion, teacherId: -1, subjectId: -1, teamId: 50)
        ev.isDownloaded = false
        mobi.parseCalendarEvent(Fixtures.calendarEventDetails, event: ev)
        let event = try XCTUnwrap(data.events.first)
        XCTAssertEqual(event.topic, "Wycieczka do muzeum")
        XCTAssertEqual(event.homeworkBody, "Zbiórka o 8:00\nPowrót o 15:00")
        XCTAssertEqual(event.teacherId, 10)
        XCTAssertEqual(event.addedDate, SDate(2024, 9, 1).millis)
        XCTAssertTrue(event.isDownloaded)
    }
}
