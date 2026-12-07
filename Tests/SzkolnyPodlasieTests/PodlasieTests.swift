//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Testy modułu Platformy Edukacyjnej Podlasie na zapisanych (spreparowanych) odpowiedziach serwera.
//

import XCTest
import SzkolnyKit
@testable import SzkolnyPodlasie
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Fixtures

enum PodlasieFixtures {
    static let login = "jan.kowalski@sp1.bialystok.podlaskie.pl"
    static let uuid = "c3a1f2e4-uuid"

    static let user = #"""
    {
      "system_message": {"code": 200},
      "Uuid": "c3a1f2e4-uuid",
      "Login": "jan.kowalski@sp1.bialystok.podlaskie.pl",
      "FirstName": "JAN",
      "LastName": "KOWALSKI",
      "SchoolName": "Szkoła Podstawowa nr 1 w Białymstoku",
      "SchoolClass": "7A",
      "ActualSchoolYear": "2023 2024",
      "ActualTermShortcut": "II",
      "URL": "https://cpdklaser.zeto.bialystok.pl/api"
    }
    """#

    static let main = #"""
    {
      "system_message": {"code": 200},
      "Uuid": "c3a1f2e4-uuid",
      "Login": "jan.kowalski@sp1.bialystok.podlaskie.pl",
      "LuckyNumber": 13,
      "Teacher": [
        {"ExternalId": 101, "FirstName": "Anna", "LastName": "Nowak", "Educator": 1},
        {"ExternalId": 102, "FirstName": "Piotr", "LastName": "Wiśniewski", "Educator": 0}
      ],
      "Timetable": [
        {"Date": "2024-05-13", "LessonNumber": 1, "TimeFrom": "08:00:00", "TimeTo": "08:45:00",
         "SchoolSubject": "Matematyka", "TeacherFirstName": "Anna", "TeacherLastName": "Nowak",
         "Group": "cała klasa", "Room": "12"},
        {"Date": "2024-05-14", "LessonNumber": 2, "TimeFrom": "08:55:00", "TimeTo": "09:40:00",
         "SchoolSubject": "Język angielski", "TeacherFirstName": "Piotr", "TeacherLastName": "Wiśniewski",
         "Group": "gr. 1", "Room": "21"},
        {"Date": "2024-05-16", "LessonNumber": 3, "TimeFrom": "09:50:00", "TimeTo": "10:35:00",
         "SchoolSubject": "Matematyka", "TeacherFirstName": "Anna", "TeacherLastName": "Nowak",
         "Group": "cała klasa", "Room": null},
        {"Date": "2024-05-27", "LessonNumber": 1, "TimeFrom": "08:00:00", "TimeTo": "08:45:00",
         "SchoolSubject": "Matematyka", "TeacherFirstName": "Anna", "TeacherLastName": "Nowak",
         "Group": "cała klasa", "Room": "12"}
      ],
      "Marks": [
        {"ExternalId": 5001, "Mark": "5", "Weight": 3, "IncludeToAverage": 1, "Color": "#ff0000",
         "Category": "Sprawdzian", "Comment": "Dział 3", "TermShortcut": "II",
         "TeacherFirstName": "Anna", "TeacherLastName": "Nowak", "SchoolSubject": "Matematyka",
         "ReceivedDate": "2024-05-10"},
        {"ExternalId": 5002, "Mark": "4+", "Weight": "2", "IncludeToAverage": 0, "Color": null,
         "Category": "Kartkówka", "TermShortcut": "I",
         "TeacherFirstName": "Piotr", "TeacherLastName": "Wiśniewski", "SchoolSubject": "Język angielski",
         "ReceivedDate": "2023-11-20"},
        {"ExternalId": 5003, "Mark": "3", "Weight": 1, "SchoolSubject": "Matematyka"}
      ],
      "MarkFinal": [
        {"ExternalId": 7001, "Mark": "bardzo dobry", "ProposedMark": "dobry", "TermShortcut": "I", "Type": "S",
         "SchoolSubject": "Matematyka"},
        {"ExternalId": 7002, "Mark": "celujący", "ProposedMark": "0", "TermShortcut": "II", "Type": "R",
         "SchoolSubject": "Język angielski"},
        {"ExternalId": 7003, "Mark": "dobry", "TermShortcut": "I", "Type": "X", "SchoolSubject": "Matematyka"}
      ],
      "News": [
        {"ExternalId": 9001, "DateFrom": "2024-05-14 08:55:00", "Name": "Test &#34;Unit 5&#34;",
         "Description": "Rozdział &#34;5&#34;", "Category": "Klasówka",
         "PersonEnteringDataFirstName": "Piotr", "PersonEnteringDataLastName": "Wiśniewski",
         "CreateDate": "2024-05-01 10:00:00"},
        {"ExternalId": 9002, "DateFrom": "2024-05-20 00:00:00", "Name": "Wycieczka do Tykocina",
         "Category": "wycieczka", "PersonEnteringDataFirstName": "Anna", "PersonEnteringDataLastName": "Nowak"},
        {"ExternalId": 9003, "DateFrom": "2024-05-21 10:00:00", "Name": "Apel", "Category": "Inne",
         "PersonEnteringDataFirstName": "Anna", "PersonEnteringDataLastName": "Nowak"},
        {"ExternalId": 9004, "DateFrom": "2024-05-22 10:00:00", "Name": "Bez autora", "Category": "Inne"}
      ],
      "Tasks": [
        {"ExternalId": "task-1", "Title": "Zadanie &#34;1&#34;", "Message": "Opis zadania",
         "Attachments": "https://cpdklaser.zeto.bialystok.pl/download?id=1&filename=karta&ext=pdf&x=1,https://cpdklaser.zeto.bialystok.pl/download?id=2&filename=zdjecie&ext=jpg&x=2"},
        {"ExternalId": "task-2", "Title": "Zadanie 2", "Message": "Opis 2", "Attachments": ""}
      ]
    }
    """#

    static func response(_ body: String, status: Int = 200, url: URL) -> HTTPResponse {
        HTTPResponse(status: status, headers: ["content-type": "application/json"], body: Data(body.utf8), url: url)
    }
}

/// Atrapa warstwy sieciowej: zapisuje żądania i zwraca odpowiedzi według ścieżki.
final class PodlasieMockTransport: @unchecked Sendable {
    var requests: [HTTPRequest] = []
    var responses: [String: (Int, String)] = [:]

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        let endpoint = request.url.path.substringAfterLast("/")
        guard let (status, body) = responses[endpoint] else {
            return PodlasieFixtures.response("{}", status: 404, url: request.url)
        }
        return PodlasieFixtures.response(body, status: status, url: request.url)
    }
}

final class PodlasieTests: XCTestCase {
    private func makeProfile(empty: Bool = false) -> Profile {
        var p = Profile(id: 1, loginStoreId: 1, loginStoreType: .podlasie, name: "Jan Kowalski",
                        studentNameLong: "Jan Kowalski", studentNameShort: "Jan K.")
        p.putStudentData("studentId", PodlasieFixtures.uuid)
        p.putStudentData("studentLogin", PodlasieFixtures.login)
        p.putStudentData("className", "7A")
        p.putStudentData("currentSemester", 2)
        p.empty = empty
        p.dateSemester1Start = SDate(2023, 9, 1)
        p.dateSemester2Start = SDate(2024, 2, 1)
        p.dateYearEnd = SDate(2024, 6, 21)
        return p
    }

    private func makeData(profile: Profile?, loginData: JSONDict = ["apiToken": "Ab12Cd34Ef"],
                          arguments: JSON? = ["weekStart": "2024-05-13"], existing: ProfileData? = nil) -> SyncData {
        let store = LoginStore(id: 1, type: .podlasie, mode: .podlasieApi, data: loginData)
        return SyncData(profile: profile, loginStore: store, http: HTTPClient(), existing: existing, arguments: arguments)
    }

    private func makeEdziennik(_ mock: PodlasieMockTransport) -> PodlasieEdziennik {
        let e = PodlasieEdziennik()
        e.transport = { try await mock.send($0) }
        return e
    }

    // MARK: Token bezpieczeństwa

    func testSecurityToken() {
        // sha256(sha256(sól + "2024-05-13 08") + sha256(token)) — policzone niezależnie (Python hashlib)
        XCTAssertEqual(PodlasieApi.securityToken(apiToken: "abcdef1234", hour: "2024-05-13 08"),
                       "88ba868b3521125cb91f08769812be4b46c3925957b23644fb51e7a84279f88d")
    }

    func testHourStringUsesWarsawTime() {
        // 2024-05-13 06:30 UTC = 08:30 CEST
        XCTAssertEqual(PodlasieApi.hourString(Date(timeIntervalSince1970: 1_715_581_800)), "2024-05-13 08")
        // 2024-01-15 23:30 UTC = 00:30 CET następnego dnia
        XCTAssertEqual(PodlasieApi.hourString(Date(timeIntervalSince1970: 1_705_361_400)), "2024-01-16 00")
    }

    func testLoginModes() {
        XCTAssertEqual(PodlasieEdziennik.loginType, .podlasie)
        let mode = PodlasieEdziennik.loginModes.first
        XCTAssertEqual(mode?.mode, .podlasieApi)
        XCTAssertEqual(mode?.fields.first?.key, "apiToken")
        XCTAssertEqual(mode?.fields.first?.validationRegex, "[a-zA-Z0-9]{10}")
        XCTAssertTrue(PodlasieData.isTrue(.string("tak")))
        XCTAssertTrue(PodlasieData.isTrue(.bool(true)))
        XCTAssertFalse(PodlasieData.isTrue(.string("")))
        XCTAssertFalse(PodlasieData.isTrue(nil))
    }

    func testLoginHelpers() {
        XCTAssertEqual(PodlasieData.schoolShortName(login: PodlasieFixtures.login), "sp1.bialystok")
        XCTAssertEqual(PodlasieData.loginShort(login: PodlasieFixtures.login), "jan.kowalski")
        XCTAssertNil(PodlasieData.schoolShortName(login: "bez-malpy"))
        XCTAssertEqual(PodlasieData.shortName("Jan Kowalski"), "Jan K.")
        XCTAssertEqual(PodlasieData.shortName("Jan"), "Jan")
        XCTAssertEqual(PodlasieData.timeFromDateTime("2024-05-14 08:55:00"), STime(8, 55, 0))
    }

    // MARK: Pierwsze logowanie

    func testFirstLoginWithLogoutDevices() async throws {
        let mock = PodlasieMockTransport()
        mock.responses["wyczyscUrzadzenia"] = (200, #"{"system_message": {"code": 200}}"#)
        mock.responses["pobierzDaneUcznia"] = (200, PodlasieFixtures.user)
        let data = makeData(profile: nil, loginData: ["apiToken": " Ab12Cd34Ef ", "logoutDevices": "tak"], arguments: nil)

        try await makeEdziennik(mock).firstLogin(data)

        XCTAssertEqual(mock.requests.map { $0.url.path }, ["/api/wyczyscUrzadzenia", "/api/pobierzDaneUcznia"])
        XCTAssertNil(data.loginStore.data["logoutDevices"])
        XCTAssertEqual(data.loginStore.getLoginData("apiToken"), "Ab12Cd34Ef")

        // parametry żądania
        let request = try XCTUnwrap(mock.requests.last)
        let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(request.method, "GET")
        XCTAssertEqual(request.url.host, "cpdklaser.zeto.bialystok.pl")
        XCTAssertEqual(query["token"], "Ab12Cd34Ef")
        XCTAssertEqual(query["ver"], "1.0.62")
        XCTAssertEqual(query["securityToken"]?.count, 64)
        let deviceId = try XCTUnwrap(data.loginStore.getLoginData("deviceId"))
        XCTAssertEqual(deviceId.count, 16)
        XCTAssertEqual(query["mobileId"], deviceId)
        XCTAssertEqual(request.headers["User-Agent"], "Dalvik/2.1.0 Android")

        let profile = try XCTUnwrap(data.firstLoginProfiles.first)
        XCTAssertEqual(data.firstLoginProfiles.count, 1)
        XCTAssertEqual(profile.loginStoreType, .podlasie)
        XCTAssertEqual(profile.name, "Jan Kowalski")
        XCTAssertEqual(profile.studentNameLong, "Jan Kowalski")
        XCTAssertEqual(profile.studentNameShort, "Jan K.")
        XCTAssertNil(profile.accountName)
        XCTAssertEqual(profile.getStudentData("studentId"), PodlasieFixtures.uuid)
        XCTAssertEqual(profile.getStudentData("studentLogin"), PodlasieFixtures.login)
        XCTAssertEqual(profile.getStudentData("schoolName"), "Szkoła Podstawowa nr 1 w Białymstoku")
        XCTAssertEqual(profile.getStudentData("className"), "7A")
        XCTAssertEqual(profile.getStudentData("schoolYear"), "2023/2024")
        XCTAssertEqual(profile.getStudentData("currentSemester", default: 0), 2)
        XCTAssertEqual(profile.getStudentData("apiUrl"), "https://cpdklaser.zeto.bialystok.pl/api")
        XCTAssertEqual(profile.studentSchoolYearStart, 2023)
        XCTAssertEqual(profile.dateSemester1Start, SDate(2023, 9, 1))
        XCTAssertEqual(profile.studentClassName, "7A")
        XCTAssertEqual(profile.userCode, "sp1.bialystok:jan.kowalski:2920241856")
    }

    func testFirstLoginWithoutLogoutDevicesSkipsLogoutRequest() async throws {
        let mock = PodlasieMockTransport()
        mock.responses["pobierzDaneUcznia"] = (200, PodlasieFixtures.user)
        let data = makeData(profile: nil, loginData: ["apiToken": "Ab12Cd34Ef", "logoutDevices": ""], arguments: nil)
        try await makeEdziennik(mock).firstLogin(data)
        XCTAssertEqual(mock.requests.map { $0.url.path }, ["/api/pobierzDaneUcznia"])
        // mobileId pozostaje stały między żądaniami
        let id = data.loginStore.getLoginData("deviceId")
        XCTAssertEqual(data.podlasieDeviceId, id)
    }

    // MARK: Błędy

    private func firstLoginError(code: Int?, status: Int = 200, loginData: JSONDict = ["apiToken": "Ab12Cd34Ef"]) async -> ApiError? {
        let mock = PodlasieMockTransport()
        let body = code.map { #"{"system_message": {"code": \#($0)}}"# } ?? "<html>"
        mock.responses["pobierzDaneUcznia"] = (status, body)
        let data = makeData(profile: nil, loginData: loginData, arguments: nil)
        do {
            try await makeEdziennik(mock).firstLogin(data)
            return nil
        } catch {
            return error as? ApiError
        }
    }

    func testSystemMessageErrors() async {
        let invalidToken = await firstLoginError(code: 5)
        XCTAssertEqual(invalidToken?.code, .loginInvalidCredentials)
        let deviceLimit = await firstLoginError(code: 4)
        XCTAssertEqual(deviceLimit?.code, .podlasieApiDeviceLimit)
        let dataMissing = await firstLoginError(code: 0)
        XCTAssertEqual(dataMissing?.code, .podlasieApiDataMissing)
        let other = await firstLoginError(code: 99)
        XCTAssertEqual(other?.code, .podlasieApiOther)
        let server = await firstLoginError(code: nil, status: 500)
        XCTAssertEqual(server?.code, .serverError)
        let invalidJson = await firstLoginError(code: nil, status: 200)
        XCTAssertEqual(invalidJson?.code, .invalidResponse)
        let noToken = await firstLoginError(code: 200, loginData: [:])
        XCTAssertEqual(noToken?.code, .loginDataMissing)
    }

    // MARK: Synchronizacja

    func testSyncMainData() async throws {
        let mock = PodlasieMockTransport()
        mock.responses["pobierzDaneUcznia"] = (200, PodlasieFixtures.main)
        let data = makeData(profile: makeProfile(empty: false))

        try await makeEdziennik(mock).sync(data, features: [])
        XCTAssertEqual(mock.requests.count, 1)
        XCTAssertTrue(data.warnings.isEmpty)

        // Zespół klasy + wychowawca
        let teamClass = try XCTUnwrap(data.teamClass)
        XCTAssertEqual(teamClass.name, "7A")
        XCTAssertEqual(teamClass.code, "sp1.bialystok:7A")
        XCTAssertEqual(teamClass.teacherId, 101)

        // Nauczyciele
        XCTAssertEqual(data.teachers[101]?.fullName, "Anna Nowak")
        XCTAssertEqual(data.teachers[102]?.fullName, "Piotr Wiśniewski")
        XCTAssertEqual(data.teachers.count, 2, "nauczyciele z planu/ocen powinni zostać dopasowani po nazwisku")

        // Szczęśliwy numerek
        XCTAssertEqual(data.luckyNumbers.map(\.number), [13])
        XCTAssertEqual(data.luckyNumbers.first?.date, .today)
        let luckyMeta = data.metadata.first { $0.thingType == .luckyNumber }
        XCTAssertEqual(luckyMeta?.seen, true)
        XCTAssertEqual(luckyMeta?.notified, false)

        // Plan lekcji: 3 lekcje w tygodniu (lekcja z 27.05 pominięta) + 4 dni bez lekcji (15, 17, 18, 19)
        let lessons = data.lessons.filter { $0.type == Lesson.typeNormal }
        XCTAssertEqual(lessons.compactMap(\.date), [SDate(2024, 5, 13), SDate(2024, 5, 14), SDate(2024, 5, 16)])
        let noLessons = data.lessons.filter { $0.type == Lesson.typeNoLessons }
        XCTAssertEqual(noLessons.compactMap(\.date), [SDate(2024, 5, 15), SDate(2024, 5, 17), SDate(2024, 5, 18), SDate(2024, 5, 19)])
        XCTAssertEqual(noLessons.first?.id, 20240515)

        let english = try XCTUnwrap(lessons.first { $0.date == SDate(2024, 5, 14) })
        XCTAssertEqual(english.lessonNumber, 2)
        XCTAssertEqual(english.startTime, STime(8, 55))
        XCTAssertEqual(english.endTime, STime(9, 40))
        XCTAssertEqual(english.classroom, "21")
        XCTAssertEqual(english.teacherId, 102)
        XCTAssertEqual(data.subjects[english.subjectId ?? -1]?.longName, "Język angielski")
        let group = try XCTUnwrap(data.teams[english.teamId ?? -1])
        XCTAssertEqual(group.name, "gr. 1")
        XCTAssertEqual(group.type, Team.typeVirtual)
        XCTAssertEqual(lessons.first?.teamId, teamClass.id)
        XCTAssertEqual(english.id, english.buildId())
        XCTAssertEqual(english.ownerId, SDate(2024, 5, 14).combine(with: STime(8, 55)))
        XCTAssertNil(lessons.last?.classroom)

        // Oceny
        let normal = data.grades.filter { $0.type == Grade.typeNormal }
        XCTAssertEqual(normal.map(\.id), [5001, 5002])
        let g1 = normal[0]
        XCTAssertEqual(g1.name, "5")
        XCTAssertEqual(g1.value, 5)
        XCTAssertEqual(g1.weight, 3)
        XCTAssertEqual(g1.color, Colors.argb(0xff0000))
        XCTAssertEqual(g1.category, "Sprawdzian")
        XCTAssertEqual(g1.comment, "Dział 3")
        XCTAssertEqual(g1.semester, 2)
        XCTAssertEqual(g1.teacherId, 101)
        XCTAssertEqual(g1.addedDate, SDate(2024, 5, 10).millis)
        XCTAssertEqual(data.subjects[g1.subjectId]?.longName, "Matematyka")
        let g2 = normal[1]
        XCTAssertEqual(g2.value, 4.5)
        XCTAssertEqual(g2.weight, 0, "IncludeToAverage = 0 → waga 0")
        XCTAssertEqual(g2.color, -1)
        XCTAssertEqual(g2.semester, 1)

        // Oceny końcowe i proponowane
        let finals = data.grades.filter { $0.type != Grade.typeNormal }
        XCTAssertEqual(Set(finals.map(\.id)), [7001, -7001, 7002])
        let sem1 = try XCTUnwrap(finals.first { $0.id == 7001 })
        XCTAssertEqual(sem1.type, Grade.typeSemester1Final)
        XCTAssertEqual(sem1.name, "5")
        XCTAssertEqual(sem1.value, 5)
        XCTAssertEqual(sem1.semester, 1)
        let proposed = try XCTUnwrap(finals.first { $0.id == -7001 })
        XCTAssertEqual(proposed.type, Grade.typeSemester1Proposed)
        XCTAssertEqual(proposed.name, "4")
        let year = try XCTUnwrap(finals.first { $0.id == 7002 })
        XCTAssertEqual(year.type, Grade.typeYearFinal)
        XCTAssertEqual(year.name, "6")
        XCTAssertEqual(year.semester, 2)
        XCTAssertEqual(data.subjects[year.subjectId]?.longName, "Język angielski")

        // Wydarzenia
        let events = data.events.filter { !$0.isHomework }
        XCTAssertEqual(events.map(\.id), [9001, 9002, 9003])
        let exam = events[0]
        XCTAssertEqual(exam.type, Event.typeExam)
        XCTAssertEqual(exam.topic, "Test \"Unit 5\"")
        XCTAssertEqual(exam.homeworkBody, "Rozdział \"5\"")
        XCTAssertEqual(exam.date, SDate(2024, 5, 14))
        XCTAssertEqual(exam.time, STime(8, 55))
        XCTAssertEqual(exam.subjectId, english.subjectId, "przedmiot z lekcji o tej samej godzinie")
        XCTAssertEqual(exam.teacherId, 102)
        XCTAssertEqual(exam.teamId, teamClass.id)
        XCTAssertEqual(exam.addedDate, SDate(2024, 5, 1).combine(with: STime(10, 0)))
        XCTAssertEqual(events[1].type, Event.typeExcursion)
        XCTAssertEqual(events[1].time, STime(0, 0))
        XCTAssertEqual(events[2].type, Event.typeDefault)
        XCTAssertEqual(events[2].subjectId, -1)

        // Zadania domowe (kolejność odwrócona jak na Androidzie)
        let homework = data.events.filter(\.isHomework)
        XCTAssertEqual(homework.map(\.id), ["task-2".crc32, "task-1".crc32])
        let hw = homework[1]
        XCTAssertEqual(hw.id, 3_386_884_591)
        XCTAssertEqual(hw.topic, "Zadanie \"1\"")
        XCTAssertEqual(hw.homeworkBody, "Opis zadania")
        XCTAssertEqual(hw.date, .today)
        XCTAssertEqual(hw.teamId, teamClass.id)
        XCTAssertEqual(hw.attachmentNames?.count, 2)
        XCTAssertEqual(hw.attachmentNames?.first,
                       "karta.pdf:https://cpdklaser.zeto.bialystok.pl/download?id=1&filename=karta&ext=pdf&x=1")
        XCTAssertEqual(hw.attachmentIds?.first, "https://cpdklaser.zeto.bialystok.pl/download?id=1&filename=karta&ext=pdf&x=1".crc32)
        XCTAssertEqual(homework[0].attachmentIds, [])

        // Metadane
        XCTAssertNotNil(data.metadata.first { $0.thingType == .event && $0.thingId == 9001 })
        XCTAssertNotNil(data.metadata.first { $0.thingType == .homework && $0.thingId == hw.id })
        XCTAssertEqual(data.metadata.filter { $0.thingType == .grade }.count, 5)
        XCTAssertTrue(data.metadata.allSatisfy { $0.thingType == .luckyNumber || (!$0.seen && !$0.notified) })

        // Modele usuwania
        XCTAssertTrue(data.toRemove.contains(.timetableBetween(SDate(2024, 5, 13), SDate(2024, 5, 19))))
        XCTAssertTrue(data.toRemove.contains(.gradesAllWithType(Grade.typeNormal)))
        for type in [Grade.typeSemester1Final, Grade.typeSemester1Proposed, Grade.typeSemester2Final,
                     Grade.typeSemester2Proposed, Grade.typeYearFinal, Grade.typeYearProposed] {
            XCTAssertTrue(data.toRemove.contains(.gradesAllWithType(type)))
        }
        XCTAssertTrue(data.toRemove.contains(.eventsFuture))
        XCTAssertTrue(data.toRemove.contains(.eventsFutureWithType(Event.typeHomework)))

        // Licznik endpointu
        XCTAssertEqual(data.endpointTimers[PodlasieConst.endpointMain]?.nextSync, SYNC_ALWAYS)
    }

    func testFirstSyncKeepsWholeTimetable() {
        let data = makeData(profile: makeProfile(empty: true))
        let json = try! JSON.parse(PodlasieFixtures.main)
        PodlasieMain.process(data, json: json, today: SDate(2024, 5, 15))
        let lessons = data.lessons.filter { $0.type == Lesson.typeNormal }
        XCTAssertEqual(lessons.count, 4, "pusty profil — zapisywany jest cały plan z odpowiedzi")
        // dni bez lekcji: od 13.05 do 27.05 bez dni z lekcjami (13, 14, 16, 27)
        XCTAssertEqual(data.lessons.filter { $0.type == Lesson.typeNoLessons }.count, 15 - 4)
        // pusty profil → metadane oznaczone jako przeczytane
        XCTAssertTrue(data.metadata.allSatisfy { $0.seen && $0.notified })
        // oceny końcowe w pustym profilu datowane na początek semestru
        XCTAssertEqual(data.grades.first { $0.id == 7001 }?.addedDate, SDate(2023, 9, 1).millis)
    }

    func testDefaultWeekIsNextWeekOnWeekend() {
        let data = makeData(profile: makeProfile(), arguments: nil)
        // sobota 18.05.2024 → następny tydzień
        let (start, end) = PodlasieMain.weekRange(data, today: SDate(2024, 5, 18))
        XCTAssertEqual(start, SDate(2024, 5, 20))
        XCTAssertEqual(end, SDate(2024, 5, 26))
        // środa → bieżący tydzień
        XCTAssertEqual(PodlasieMain.weekRange(data, today: SDate(2024, 5, 15)).0, SDate(2024, 5, 13))
    }

    func testEventUsesLessonFromExistingData() {
        var existing = ProfileData(profileId: 1)
        var lesson = Lesson(profileId: 1, id: 1)
        lesson.date = SDate(2024, 6, 3)
        lesson.startTime = STime(10, 0)
        lesson.subjectId = 777
        existing.lessons = [lesson]
        let data = makeData(profile: makeProfile(), existing: existing)
        let row = try! JSON.parse(#"{"ExternalId": 1, "DateFrom": "2024-06-03 10:00:00", "Name": "x", "Category": "praca domowa", "PersonEnteringDataFirstName": "A", "PersonEnteringDataLastName": "B"}"#)
        PodlasieMain.processEvents(data, rows: [row])
        XCTAssertEqual(data.events.first?.subjectId, 777)
        XCTAssertEqual(data.events.first?.type, Event.typeHomework)
        XCTAssertEqual(data.metadata.first?.thingType, .homework)
    }

    func testSyncMergesIntoProfileData() async throws {
        let mock = PodlasieMockTransport()
        mock.responses["pobierzDaneUcznia"] = (200, PodlasieFixtures.main)
        let data = makeData(profile: makeProfile())
        try await makeEdziennik(mock).sync(data, features: [.grades])
        var stored = ProfileData(profileId: 1)
        stored.apply(data)
        XCTAssertEqual(stored.grades.count, 5)
        XCTAssertEqual(stored.lessons(on: SDate(2024, 5, 14)).count, 1)
        XCTAssertTrue(stored.hasTimetable(for: SDate(2024, 5, 15)))
        XCTAssertEqual(stored.teams.first { $0.type == Team.typeClass }?.teacherId, 101)
    }
}
