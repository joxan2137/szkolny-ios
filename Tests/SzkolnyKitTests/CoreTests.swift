//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import XCTest
@testable import SzkolnyKit

final class DateTimeTests: XCTestCase {
    func testDateParsing() {
        XCTAssertEqual(SDate.fromYmd("2024-09-02"), SDate(2024, 9, 2))
        XCTAssertEqual(SDate.fromYmd("2024-09-02 08:00:00"), SDate(2024, 9, 2))
        XCTAssertEqual(SDate.fromDmy("02.09.2024"), SDate(2024, 9, 2))
        XCTAssertEqual(SDate(value: 20240902), SDate(2024, 9, 2))
        XCTAssertEqual(SDate(2024, 9, 2).value, 20240902)
    }

    func testWeekDay() {
        // 2 września 2024 był poniedziałkiem
        XCTAssertEqual(SDate(2024, 9, 2).weekDay, 0)
        XCTAssertEqual(SDate(2024, 9, 8).weekDay, 6)
        XCTAssertEqual(SDate(2024, 9, 5).weekStart, SDate(2024, 9, 2))
        XCTAssertEqual(SDate(2024, 9, 2).adding(days: 30), SDate(2024, 10, 2))
        XCTAssertEqual(SDate(2024, 12, 31).adding(days: 1), SDate(2025, 1, 1))
    }

    func testTime() {
        XCTAssertEqual(STime.fromHms("8:05"), STime(8, 5))
        XCTAssertEqual(STime.fromHms("08:05:30"), STime(8, 5, 30))
        XCTAssertEqual(STime(8, 0).adding(minutes: 45), STime(8, 45))
        XCTAssertEqual(STime(8, 5).stringHHmm, "08:05")
    }

    func testIso() {
        let ms = SDate.isoToMillis("2024-09-02T08:00:00+02:00")
        XCTAssertEqual(ms, SDate(2024, 9, 2).combine(with: STime(8, 0)))
        XCTAssertEqual(SDate.isoToMillis("2024-09-02 08:00:00"), SDate(2024, 9, 2).combine(with: STime(8, 0)))
    }

    func testCodable() throws {
        let d = SDate(2024, 9, 2)
        let enc = try JSONEncoder().encode([d])
        XCTAssertEqual(String(data: enc, encoding: .utf8), "[20240902]")
        XCTAssertEqual(try JSONDecoder().decode([SDate].self, from: enc), [d])
    }
}

final class JSONTests: XCTestCase {
    func testParsingAndAccessors() throws {
        let json = try JSON.parse(#"{"Id": 12, "Name": "Ala", "Weight": "2.5", "Flag": true, "Obj": {"Id": "7"}, "Arr": [1,2,3], "Null": null}"#)
        XCTAssertEqual(json.getLong("Id"), 12)
        XCTAssertEqual(json.getString("Id"), "12")
        XCTAssertEqual(json.getString("Name"), "Ala")
        XCTAssertEqual(json.getFloat("Weight"), 2.5)
        XCTAssertEqual(json.getBoolean("Flag"), true)
        XCTAssertEqual(json.getJsonObject("Obj")?.getLong("Id"), 7)
        XCTAssertEqual(json.getJsonArray("Arr")?.count, 3)
        XCTAssertNil(json.getString("Null"))
        XCTAssertNil(json.getJsonObject("Name"))
    }

    func testRoundTrip() throws {
        let j: JSON = ["a": 1, "b": [true, "x"], "c": nil]
        let back = try JSON.parse(j.serialized())
        XCTAssertEqual(back, j)
    }
}

final class CookieTests: XCTestCase {
    func testSplitAndParse() {
        let header = "A=1; Path=/; Expires=Wed, 21 Oct 2099 07:28:00 GMT, B=2; Domain=.example.com; Path=/, C=3"
        let parts = CookieJar.splitSetCookie(header)
        XCTAssertEqual(parts.count, 3)
        let jar = CookieJar()
        jar.store(setCookieHeaders: [header], for: URL(string: "https://www.example.com/login")!)
        XCTAssertEqual(jar.get("A"), "1")
        XCTAssertEqual(jar.get("B"), "2")
        XCTAssertEqual(jar.header(for: URL(string: "https://api.example.com/")!), "B=2")
        let h = jar.header(for: URL(string: "https://www.example.com/x")!) ?? ""
        XCTAssertTrue(h.contains("A=1") && h.contains("B=2") && h.contains("C=3"))
    }

    func testExpiredRemoves() {
        let jar = CookieJar()
        let url = URL(string: "https://example.com/")!
        jar.store(setCookieHeaders: ["S=abc"], for: url)
        XCTAssertEqual(jar.get("S"), "abc")
        jar.store(setCookieHeaders: ["S=; Max-Age=0"], for: url)
        XCTAssertNil(jar.get("S"))
    }
}

final class UtilTests: XCTestCase {
    func testCrc32() {
        // wartość referencyjna z java.util.zip.CRC32
        XCTAssertEqual("Matematyka".crc32, Int64(CRC32.checksum(Data("Matematyka".utf8))))
        XCTAssertEqual("123456789".crc32, 0xCBF43926)
    }

    func testNames() {
        XCTAssertEqual("  jan   KOWALSKI ".fixName(), "Jan Kowalski")
        XCTAssertEqual("anna nowak-kowalska".fixName(), "Anna Nowak-Kowalska")
        XCTAssertEqual("Jan Kowalski".nameInitials(), "JK")
    }

    func testHtml() {
        XCTAssertEqual("Za&#380;&oacute;&#322;&#263; &amp; g&#281;&#347;l&#261;".htmlDecoded, "Zażółć & gęślą")
        XCTAssertEqual("<p>Ala<br/>ma <b>kota</b></p>".htmlToPlainText, "Ala\nma kota")
    }

    func testRegex() {
        XCTAssertEqual("id=123&x=4".firstMatch("id=(\\d+)")?[1], "123")
        XCTAssertEqual("a1b2c3".allMatches("[a-z](\\d)").map { $0[1] }, ["1", "2", "3"])
    }
}

final class GradesTests: XCTestCase {
    private func grade(_ name: String, weight: Float, semester: Int = 1, type: Int = Grade.typeNormal) -> Grade {
        Grade(profileId: 1, id: Int64.random(in: 1...1_000_000), name: name, type: type, value: GradesManager.value(of: name),
              weight: weight, color: 0, category: nil, description: nil, comment: nil, semester: semester, teacherId: 1, subjectId: 1)
    }

    func testValues() {
        XCTAssertEqual(GradesManager.value(of: "4+"), 4.5)
        XCTAssertEqual(GradesManager.value(of: "5-"), 4.75)
        XCTAssertEqual(GradesManager.value(of: "bardzo dobry"), 5)
        XCTAssertEqual(GradesManager.numberName(of: "dobry plus"), "4+")
        XCTAssertEqual(GradesManager.roundedGrade(3.74), 3)
        XCTAssertEqual(GradesManager.roundedGrade(3.75), 4)
    }

    func testWeightedAverage() {
        let m = GradesManager(config: GradesConfig())
        let avg = m.average(of: [grade("5", weight: 3), grade("3", weight: 1)])
        XCTAssertEqual(avg!, 4.5, accuracy: 0.001)
    }

    func testPlusMinusConfig() {
        var c = GradesConfig()
        c.plusValue = 0.33
        c.minusValue = 0.33
        let m = GradesManager(config: c)
        XCTAssertEqual(m.gradeValue(grade("4+", weight: 1)), 4.33, accuracy: 0.001)
        XCTAssertEqual(m.gradeValue(grade("-5", weight: 1)), 4.67, accuracy: 0.001)
    }

    func testYearAverageModes() {
        var c = GradesConfig()
        c.yearAverageMode = GradesConfig.yearAvg1Avg2Avg
        let m = GradesManager(config: c)
        let r = m.averages(for: [grade("5", weight: 1, semester: 1), grade("3", weight: 1, semester: 2)])
        XCTAssertEqual(r.yearAverage!, 4, accuracy: 0.001)
    }
}

final class MergeTests: XCTestCase {
    private func sync(_ existing: ProfileData?) -> SyncData {
        var p = Profile(id: 1, loginStoreId: 1, loginStoreType: .demo)
        p.empty = false
        return SyncData(profile: p, loginStore: LoginStore(id: 1, type: .demo, mode: .demo), http: HTTPClient(), existing: existing)
    }

    func testTimetableReplaceWeek() {
        var data = ProfileData(profileId: 1)
        var l1 = Lesson(profileId: 1, id: 1)
        l1.date = SDate(2024, 9, 2); l1.startTime = STime(8, 0)
        var l2 = Lesson(profileId: 1, id: 2)
        l2.date = SDate(2024, 9, 16); l2.startTime = STime(8, 0)
        data.lessons = [l1, l2]

        let s = sync(data)
        var l3 = Lesson(profileId: 1, id: 3)
        l3.date = SDate(2024, 9, 3); l3.startTime = STime(9, 0)
        s.lessons = [l3]
        s.toRemove = [.timetableBetween(SDate(2024, 9, 2), SDate(2024, 9, 8))]
        data.apply(s)
        XCTAssertEqual(Set(data.lessons.map(\.id)), [2, 3])
    }

    func testEventsKeepUserFieldsAndManual() {
        var data = ProfileData(profileId: 1)
        let future = SDate.today.adding(days: 3)
        var e1 = Event(profileId: 1, id: 1, date: future, time: nil, topic: "A", color: nil, type: Event.typeExam, teacherId: 1, subjectId: 1, teamId: 1)
        e1.isDone = true
        var manual = Event(profileId: 1, id: 2, date: future, time: nil, topic: "Moje", color: nil, type: Event.typeDefault, teacherId: -1, subjectId: -1, teamId: -1)
        manual.addedManually = true
        let e3 = Event(profileId: 1, id: 3, date: future, time: nil, topic: "Usunięte", color: nil, type: Event.typeExam, teacherId: 1, subjectId: 1, teamId: 1)
        data.events = [e1, manual, e3]

        let s = sync(data)
        s.events = [Event(profileId: 1, id: 1, date: future, time: nil, topic: "A2", color: nil, type: Event.typeExam, teacherId: 1, subjectId: 1, teamId: 1)]
        s.toRemove = [.eventsFuture]
        data.apply(s)
        XCTAssertEqual(Set(data.events.map(\.id)), [1, 2])
        XCTAssertEqual(data.events.first { $0.id == 1 }?.isDone, true)
        XCTAssertEqual(data.events.first { $0.id == 1 }?.topic, "A2")
    }

    func testMetadataNotifications() {
        var data = ProfileData(profileId: 1)
        let s = sync(data)
        s.grades = [Grade(profileId: 1, id: 10, name: "5", type: 0, value: 5, weight: 1, color: 0, category: nil, description: nil,
                          comment: nil, semester: 1, teacherId: 1, subjectId: 1)]
        s.addMetadata(.grade, 10)
        let new = data.apply(s)
        XCTAssertEqual(new.count, 1)
        // druga synchronizacja nie powinna ponownie zgłaszać tej samej oceny
        let s2 = sync(data)
        s2.addMetadata(.grade, 10)
        XCTAssertEqual(data.apply(s2).count, 0)
    }

    func testMessageBodyPreserved() {
        var data = ProfileData(profileId: 1)
        data.messages = [Message(profileId: 1, id: 1, type: 0, subject: "S", body: "Treść", senderId: 5)]
        let s = sync(data)
        s.messages = [Message(profileId: 1, id: 1, type: 0, subject: "S", body: nil, senderId: 5)]
        data.apply(s)
        XCTAssertEqual(data.messages.first?.body, "Treść")
    }
}

final class DemoSyncTests: XCTestCase {
    func testDemoFirstLoginAndSync() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("szkolny-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = DataStore(directory: dir, secrets: FileSecretStore(directory: dir.appendingPathComponent("secrets")))
        let manager = SyncManager(store: store)
        let (loginStore, profiles) = try await manager.firstLogin(type: .demo, mode: .demo, data: [:])
        XCTAssertEqual(profiles.count, 1)
        manager.saveFirstLogin(loginStore: loginStore, profiles: profiles)
        let pid = profiles[0].id
        let first = try await manager.sync(profileId: pid)
        XCTAssertTrue(first.notifications.isEmpty, "Pierwsza synchronizacja nie powinna generować powiadomień")
        let data = store.data(pid)
        XCTAssertFalse(data.grades.isEmpty)
        XCTAssertFalse(data.lessons.isEmpty)
        XCTAssertFalse(data.events.isEmpty)
        XCTAssertEqual(store.profile(pid)?.empty, false)
        // ponowna synchronizacja nie duplikuje danych
        try await manager.sync(profileId: pid)
        XCTAssertEqual(store.data(pid).grades.count, data.grades.count)
        // trwałość
        store.invalidateCache()
        XCTAssertEqual(store.data(pid).grades.count, data.grades.count)
        XCTAssertNotNil(store.loginStore(loginStore.id))
        let msg = try await manager.getMessage(profileId: pid, message: store.data(pid).messages.first { $0.id == 1 }!)
        XCTAssertNotNil(msg.body)
        XCTAssertTrue(msg.hasAttachments)
    }
}
