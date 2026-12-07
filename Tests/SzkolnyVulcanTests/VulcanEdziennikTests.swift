//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Testy całego przepływu (rejestracja, pierwsze logowanie, synchronizacja, wiadomości, załączniki)
// z atrapą serwera API Hebe, która weryfikuje podpis każdego zapytania.
//

import XCTest
import SzkolnyKit
@testable import SzkolnyVulcan

final class VulcanEdziennikTests: XCTestCase {
    private var server: FakeHebeServer!
    private var edziennik: VulcanEdziennik!

    override func setUpWithError() throws {
        try super.setUpWithError()
        // atrapa serwera weryfikuje podpisy RSA — wymaga frameworka Security (platformy Apple)
        try XCTSkipUnless(HebePrivateKey.isSupported, "RSA wymaga frameworka Security (platformy Apple)")
        VulcanEdziennik.firebaseToken = nil
        server = FakeHebeServer()
        server.installSyncRoutes()
        server.routes["register/new"] = FakeHebeServer.envelope("""
            {"LoginId": 1001, "RestURL": "https://lekcjaplus.vulcan.net.pl/powiatwulkanowy/api", "UserLogin": "maria@example.com", "UserName": "maria@example.com"}
            """)
        edziennik = VulcanEdziennik()
        let server = self.server!
        edziennik.transport = { try server.handle($0) }
    }

    override func tearDown() {
        VulcanEdziennik.firebaseToken = nil
        if let server { XCTAssertEqual(server.signatureFailures, []) }
        super.tearDown()
    }

    private func assertThrows(_ code: ErrorCode, file: StaticString = #filePath, line: UInt = #line,
                              _ block: () async throws -> Void) async {
        do {
            try await block()
            XCTFail("Oczekiwano błędu \(code)", file: file, line: line)
        } catch let e as ApiError {
            XCTAssertEqual(e.code, code, "\(e)", file: file, line: line)
        } catch {
            XCTFail("Nieoczekiwany błąd: \(error)", file: file, line: line)
        }
    }

    /// Pierwsze logowanie — zwraca dane (z danymi logowania po rejestracji).
    private func firstLogin() async throws -> SyncData {
        let data = VulcanTestEnv.syncData(profile: nil, loginStore: VulcanTestEnv.formLoginStore(id: 5))
        try await edziennik.firstLogin(data)
        return data
    }

    // MARK: Pierwsze logowanie

    func testFirstLogin() async throws {
        var progress: [Double] = []
        let data = VulcanTestEnv.syncData(profile: nil, loginStore: VulcanTestEnv.formLoginStore(id: 5))
        data.onProgress = { progress.append($0.fraction) }
        try await edziennik.firstLogin(data)

        XCTAssertEqual(server.paths, ["register/new", "register/hebe"])
        let register = server.requests[0]
        XCTAssertEqual(register.request.method, "POST")
        XCTAssertEqual(register.request.url.absoluteString, VulcanTestEnv.baseUrl + "api/mobile/register/new")
        XCTAssertEqual(register.body?.keys.sorted(), ["API", "AppName", "AppVersion", "CertificateId", "Envelope",
                                                      "FirebaseToken", "RequestId", "Timestamp", "TimestampFormatted"])
        XCTAssertTrue(register.rawBody?.hasPrefix("{\"AppName\":\"DzienniczekPlus 2.0\",\"AppVersion\":\"22.09.02 (G)\",") ?? false)
        let payload = try XCTUnwrap(register.envelope)
        XCTAssertEqual(payload.getString("OS"), "Android")
        XCTAssertEqual(payload.getString("PIN"), "123456")
        XCTAssertEqual(payload.getString("SecurityToken"), "3S1ABCD")
        XCTAssertEqual(payload.getString("CertificateType"), "RSA_PEM")
        XCTAssertEqual(payload.getString("DeviceModel"), VulcanSession.deviceName)
        XCTAssertNotNil(payload.getString("SelfIdentifier")?.firstMatch("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-0005-146f72616e7a$"))
        let certificate = try XCTUnwrap(payload.getString("Certificate"))
        XCTAssertEqual(payload.getString("CertificateThumbprint"), HebeSigner.publicHash(certificate))
        XCTAssertNil(register.request.headers["vContext"])

        let students = server.requests[1]
        XCTAssertEqual(students.request.method, "GET")
        XCTAssertEqual(students.request.url.absoluteString, VulcanTestEnv.baseUrl + "api/mobile/register/hebe?lastSyncDate=null")

        // dane logowania po rejestracji
        let store = data.loginStore
        XCTAssertEqual(store.getLoginData("hebePublicKey"), certificate)
        XCTAssertEqual(store.getLoginData("hebePublicHash"), HebeSigner.publicHash(certificate))
        XCTAssertNotNil(try? HebeSigner.privateKey(store.getLoginData("hebePrivateKey") ?? ""))
        XCTAssertEqual(store.getLoginJson("apiToken"), .object(["powiatwulkanowy": "3S1"]))
        for key in ["apiPin", "deviceToken", "devicePin", "symbol"] {
            XCTAssertFalse(store.hasLoginData(key), key)
        }

        XCTAssertEqual(data.firstLoginProfiles.map(\.name), ["Jan Kowalski", "Anna Kowalska"])
        XCTAssertEqual(data.firstLoginProfiles.map(\.id), [5, 6])
        XCTAssertEqual(progress.last, 1.0)
    }

    func testFirstLoginInvalidPin() async {
        server.routes["register/new"] = FakeHebeServer.error(203, "Invalid PIN", envelope: "{\"AvailableRetries\":1}")
        await assertThrows(.loginVulcanInvalidPin1Remaining) { _ = try await self.firstLogin() }
        XCTAssertEqual(server.paths, ["register/new"])
    }

    func testFirstLoginExpiredToken() async {
        server.routes["register/new"] = FakeHebeServer.error(201, "Token expired")
        await assertThrows(.loginVulcanExpiredToken) { _ = try await self.firstLogin() }
    }

    func testFirstLoginMissingPin() async {
        let data = VulcanTestEnv.syncData(profile: nil, loginStore: VulcanTestEnv.formLoginStore(pin: nil))
        await assertThrows(.loginDataMissing) { try await self.edziennik.firstLogin(data) }
        XCTAssertTrue(server.requests.isEmpty)
    }

    func testFirstLoginNoPupils() async {
        server.routes["register/hebe"] = FakeHebeServer.error(200, "Class not found")
        await assertThrows(.loginVulcanNoPupils) { _ = try await self.firstLogin() }
    }

    func testFirstLoginUnknownTokenPrefixUsesRoutingRules() async throws {
        var routingRequests = 0
        server.external = { request in
            guard request.url.absoluteString == VulcanApi.routingRulesUrl else { return nil }
            routingRequests += 1
            return HTTPResponse(status: 200, headers: [:],
                                body: Data("3S1,https://lekcjaplus.vulcan.net.pl\nXY1,https://uonetplus-komunikacja.example.pl\n".utf8),
                                url: request.url)
        }
        let data = VulcanTestEnv.syncData(profile: nil, loginStore: VulcanTestEnv.formLoginStore(token: "XY1ABCD"))
        try await edziennik.firstLogin(data)
        XCTAssertEqual(routingRequests, 1)
        XCTAssertEqual(server.requests.first?.request.url.absoluteString,
                       "https://uonetplus-komunikacja.example.pl/powiatwulkanowy/api/mobile/register/new")
        XCTAssertEqual(data.loginStore.getLoginData("apiUrl"), "https://uonetplus-komunikacja.example.pl/powiatwulkanowy/")
        XCTAssertEqual(data.firstLoginProfiles.count, 2)

        // nieznany prefiks bez reguły
        let unknown = VulcanTestEnv.syncData(profile: nil, loginStore: VulcanTestEnv.formLoginStore(token: "QQ9ABCD"))
        await assertThrows(.loginVulcanInvalidToken) { try await self.edziennik.firstLogin(unknown) }
    }

    // MARK: Synchronizacja

    private func syncedData(currentSemester: Int = 1, features: Set<FeatureType> = [],
                            configure: ((FakeHebeServer) -> Void)? = nil) async throws -> SyncData {
        server.installSyncRoutes(currentSemester: currentSemester)
        configure?(server)
        let login = try await firstLogin()
        let profile = try XCTUnwrap(login.firstLoginProfiles.first)
        let data = VulcanTestEnv.syncData(profile: profile, loginStore: login.loginStore)
        server.clearRequests()
        try await edziennik.sync(data, features: features)
        return data
    }

    func testFullSync() async throws {
        let data = try await syncedData()
        XCTAssertEqual(data.warnings.map(\.description), [])
        XCTAssertEqual(server.paths, [
            "register/hebe", "addressbook", "schedule/byPupil", "schedule/changes/byPupil", "exam/byPupil", "grade/byPupil",
            "grade/summary/byPupil", "homework/byPupil", "note/byPupil", "lesson/byPupil", "teacher/byPeriod", "school/lucky",
            "messagebox", "messagebox/addressbook", "messagebox/message/byBox", "messagebox/message/byBox",
        ])
        // wszystkie zapytania pod adresem szkoły, z kontekstem ucznia
        for request in server.requests {
            XCTAssertTrue(request.request.url.absoluteString.hasPrefix(VulcanTestEnv.fullUrl), request.relativeUrl)
            XCTAssertEqual(request.request.headers["vContext"], "Uczen", request.relativeUrl)
        }

        let grades = try XCTUnwrap(server.requests.first { $0.path == "grade/byPupil" })
        XCTAssertEqual(grades.queryOrder, ["unitId", "pupilId", "periodId", "lastId", "pageSize", "lastSyncDate"])
        XCTAssertEqual(grades.query["pupilId"], "1234")
        XCTAssertEqual(grades.query["periodId"], "101")
        XCTAssertEqual(grades.query["lastSyncDate"], "2026-09-01 00:00:00")
        XCTAssertTrue(grades.relativeUrl.hasSuffix("lastSyncDate=2026-09-01%2000%3A00%3A00"))
        let timetable = try XCTUnwrap(server.requests.first { $0.path == "schedule/byPupil" })
        XCTAssertNotNil(timetable.query["dateFrom"])
        XCTAssertNotNil(timetable.query["dateTo"])
        let attendance = try XCTUnwrap(server.requests.first { $0.path == "lesson/byPupil" })
        XCTAssertEqual(attendance.query["dateFrom"], "2026-09-01")
        XCTAssertEqual(attendance.query["dateTo"], "2027-01-31")
        XCTAssertEqual(server.requests.first { $0.path == "addressbook" }?.query["loginId"], "1001")
        XCTAssertEqual(server.requests.first { $0.path == "teacher/byPeriod" }?.query["periodId"], "101")
        XCTAssertEqual(server.requests.first { $0.path == "school/lucky" }?.query["constituentId"], "3")
        XCTAssertEqual(server.requests.first { $0.path == "messagebox/addressbook" }?.query["box"], "box-jan")
        XCTAssertEqual(server.requests.filter { $0.path == "messagebox/message/byBox" }.map { $0.query["folder"] }, ["1", "2"])

        // dane
        XCTAssertEqual(data.profile?.getStudentData("messageBoxKey"), "box-jan")
        XCTAssertEqual(data.grades.filter { $0.type == Grade.typeNormal }.count, 4)
        XCTAssertEqual(data.grades.filter { $0.type != Grade.typeNormal }.count, 3)
        XCTAssertEqual(Set(data.events.map(\.id)), [3001, 3002, 3004, 4001, 4002])
        XCTAssertEqual(data.lessons.filter { $0.type != Lesson.typeNoLessons }.count, 5)
        XCTAssertEqual(data.notices.count, 2)
        XCTAssertEqual(data.attendances.count, 4)
        XCTAssertEqual(data.luckyNumbers.map(\.number), [13])
        XCTAssertEqual(data.messages.map(\.type), [Message.typeReceived, Message.typeReceived, Message.typeSent])
        XCTAssertEqual(data.teamClass?.name, "3Ti")
        let anna = try XCTUnwrap(data.teachers[77])
        XCTAssertEqual(anna.loginId, "t-77;P;Anna Nowak - P - (ZSE)")
        XCTAssertTrue(anna.isType(Teacher.typeEducator))
        XCTAssertTrue(anna.subjects.contains(11))
        // nowy profil — wszystko oznaczone jako przeczytane (poza nieprzeczytanymi wiadomościami)
        XCTAssertTrue(data.metadata.filter { $0.thingType != .message }.allSatisfy(\.seen))
        XCTAssertEqual(data.metadata.filter { $0.thingType == .message && !$0.seen }.count, 1)

        // liczniki endpointów
        for id in [3000, 3010, 3020, 3030, 3040, 3050, 3060, 3070, 3080, 3110, 3200, 3500, 3501, 3510, 3520] {
            XCTAssertNotNil(data.endpointTimers[id], "endpoint \(id)")
        }
        XCTAssertNil(data.endpointTimers[3005])
        XCTAssertEqual(data.endpointTimers[3520]?.featureType, .messagesSent)
    }

    func testSyncSelectedFeatures() async throws {
        let data = try await syncedData(features: [.grades])
        XCTAssertEqual(server.paths, ["register/hebe", "addressbook", "grade/byPupil", "grade/summary/byPupil",
                                      "teacher/byPeriod", "school/lucky", "messagebox", "messagebox/addressbook"])
        XCTAssertTrue(data.lessons.isEmpty)
        XCTAssertTrue(data.messages.isEmpty)
    }

    func testSyncUsesLastSync() async throws {
        let login = try await firstLogin()
        var profile = try XCTUnwrap(login.firstLoginProfiles.first)
        profile.empty = false
        var existing = ProfileData(profileId: profile.id)
        var timer = EndpointTimer(profileId: profile.id, endpointId: VulcanEndpoint.hebeGrades)
        timer.lastSync = 1796637600000
        timer.nextSync = SYNC_ALWAYS
        existing.endpointTimers[VulcanEndpoint.hebeGrades] = timer
        let data = VulcanTestEnv.syncData(profile: profile, loginStore: login.loginStore, existing: existing)
        server.clearRequests()
        try await edziennik.sync(data, features: [.grades])
        let grades = try XCTUnwrap(server.requests.first { $0.path == "grade/byPupil" })
        XCTAssertEqual(grades.query["lastSyncDate"], "2026-12-07 11:00:00")
        // istniejący profil — nowe oceny nieprzeczytane
        XCTAssertEqual(data.metadata.first { $0.thingType == .grade }?.seen, false)
    }

    func testFirstSemesterSyncInSecondSemester() async throws {
        let data = try await syncedData(currentSemester: 2)
        XCTAssertEqual(server.requests.filter { $0.path == "grade/byPupil" }.map { $0.query["periodId"] }, ["101", "102"])
        XCTAssertEqual(server.requests.filter { $0.path == "grade/summary/byPupil" }.map { $0.query["periodId"] }, ["101", "102"])
        XCTAssertEqual(server.requests.filter { $0.path == "lesson/byPupil" }.map { $0.query["dateFrom"] },
                       ["2026-09-01", "2027-02-01"])
        // pozostałe endpointy raz
        XCTAssertEqual(server.requests.filter { $0.path == "exam/byPupil" }.count, 1)
        // (jak na Androidzie — endpointy bez podziału na semestry wykonywane z ustawieniami 1. semestru)
        XCTAssertEqual(server.requests.filter { $0.path == "teacher/byPeriod" }.map { $0.query["periodId"] }, ["101"])
        XCTAssertEqual(Set(data.grades.filter { $0.type == Grade.typeNormal }.map(\.semester)), [1, 2])
        XCTAssertEqual(Set(data.grades.filter { $0.type != Grade.typeNormal }.map(\.type)),
                       [Grade.typeSemester1Proposed, Grade.typeSemester1Final, Grade.typeSemester2Proposed,
                        Grade.typeSemester2Final])
        // zapisany semestr bez zmian
        XCTAssertEqual(data.profile?.getStudentData("studentSemesterId", default: 0), 102)
    }

    func testSyncNonFatalErrorIsWarning() async throws {
        let data = try await syncedData {
            $0.routes["note/byPupil"] = FakeHebeServer.error(200, "Entity not found")
        }
        XCTAssertEqual(data.warnings.map(\.code), [.vulcanHebeEntityNotFound])
        XCTAssertEqual(data.warnings.first?.tag, "VulcanHebeNotices")
        XCTAssertEqual(data.warnings.first?.isCritical, false)
        XCTAssertTrue(data.notices.isEmpty)
        XCTAssertFalse(data.attendances.isEmpty)
        XCTAssertNil(data.endpointTimers[VulcanEndpoint.hebeNotices])
    }

    func testSyncFatalError() async throws {
        let login = try await firstLogin()
        let data = VulcanTestEnv.syncData(profile: login.firstLoginProfiles[0], loginStore: login.loginStore)
        server.routes["exam/byPupil"] = FakeHebeServer.error(108, "Certificate not found")
        server.clearRequests()
        await assertThrows(.vulcanHebeCertificateGone) { try await self.edziennik.sync(data, features: []) }
        XCTAssertEqual(server.paths.last, "exam/byPupil")
    }

    func testSyncWithoutProfile() async {
        let data = VulcanTestEnv.syncData(profile: nil)
        await assertThrows(.profileMissing) { try await self.edziennik.sync(data, features: []) }
    }

    func testSyncPushConfig() async throws {
        VulcanEdziennik.firebaseToken = "fcm-token-123"
        let data = try await syncedData(features: [.timetable])
        let push = try XCTUnwrap(server.requests.first { $0.path == "push/all" })
        XCTAssertEqual(push.request.method, "POST")
        XCTAssertEqual(push.envelope, "on")
        XCTAssertEqual(push.body?.getString("FirebaseToken"), "fcm-token-123")
        XCTAssertEqual(data.profile?.getStudentData("hebePushToken"), "fcm-token-123")
    }

    // MARK: Wiadomości

    private func messageData(seen: Bool) -> (SyncData, Message) {
        let message = Message(profileId: 1, id: HebeFixtures.messageUuid1.crc32, type: Message.typeReceived,
                              subject: "Wycieczka", body: "Treść", senderId: 77, addedDate: 1794735000000)
        var existing = ProfileData(profileId: 1)
        existing.messages = [message]
        existing.metadata[Metadata.key(.message, message.id)] = Metadata(profileId: 1, thingType: .message,
                                                                        thingId: message.id, seen: seen, notified: true)
        existing.cache["messageMeta"] = .object([String(message.id): ["uuid": .string(HebeFixtures.messageUuid1),
                                                                        "globalKey": "gk-1", "threadKey": "tk-1"]])
        server.certificate = VulcanTestEnv.keyPair.publicPem
        return (VulcanTestEnv.syncData(existing: existing), message)
    }

    func testGetMessageMarksAsRead() async throws {
        let (data, message) = messageData(seen: false)
        try await edziennik.getMessage(data, message: message)
        XCTAssertEqual(server.paths, ["messagebox/message/status"])
        let request = server.requests[0]
        XCTAssertEqual(request.request.method, "POST")
        XCTAssertTrue(request.rawBody?.contains(
            "\"Envelope\":{\"BoxKey\":\"box-jan\",\"MessageKey\":\"\(HebeFixtures.messageUuid1)\",\"Status\":1}") ?? false)
        XCTAssertEqual(data.setSeenMetadata.map(\.seen), [true])
        XCTAssertEqual(data.messageRecipients.first?.messageId, message.id)
        XCTAssertGreaterThan(data.messageRecipients.first?.readDate ?? 0, 0)
    }

    func testGetMessageAlreadyRead() async throws {
        let (data, message) = messageData(seen: true)
        try await edziennik.getMessage(data, message: message)
        XCTAssertTrue(server.requests.isEmpty)
    }

    func testSendMessage() async throws {
        server.certificate = VulcanTestEnv.keyPair.publicPem
        let data = VulcanTestEnv.syncData()
        let recipient = Teacher(profileId: 1, id: 77, name: "Anna", surname: "Nowak", loginId: "t-77;P;Anna Nowak - P - (ZSE)")
        try await edziennik.sendMessage(data, recipients: [recipient], subject: "Pytanie", text: "Czy jutro\njest sprawdzian?")
        XCTAssertEqual(server.paths, ["messagebox/message", "messagebox/message/byBox"])
        let send = server.requests[0]
        XCTAssertEqual(send.request.method, "POST")
        let payload = try XCTUnwrap(send.envelope)
        XCTAssertEqual(payload.getString("Subject"), "Pytanie")
        XCTAssertEqual(payload.getString("Content"), "Czy jutro\njest sprawdzian?")
        XCTAssertEqual(payload.getString("Partition"), "powiatwulkanowy-000088")
        XCTAssertEqual(payload.getString("Owner"), "box-jan")
        XCTAssertEqual(payload.getString("ThreadKey"), payload.getString("GlobalKey"))
        XCTAssertNotNil(payload.getJsonObject("DateSent")?.getLong("Timestamp"))
        XCTAssertTrue(payload["DateRead"]?.isNull ?? false)
        XCTAssertEqual(payload.getJsonObject("Sender")?.getString("GlobalKey"), "box-jan")
        XCTAssertEqual(payload.getJsonObject("Sender")?.getString("Name"), "Maria Kowalska - R - (Jan Kowalski) - (ZSE)")
        let receiver = try XCTUnwrap(payload.getJsonArray("Receiver")?.first)
        XCTAssertEqual(receiver.getString("Id"), "box-jan-t-77")
        XCTAssertEqual(receiver.getString("GlobalKey"), "t-77")
        XCTAssertEqual(receiver.getString("Group"), "P")
        XCTAssertEqual(receiver.getString("Name"), "Anna Nowak - P - (ZSE)")
        XCTAssertTrue(send.rawBody?.contains("\"Envelope\":{\"Id\":\"") ?? false)
        // po wysłaniu — odświeżenie wysłanych
        XCTAssertEqual(server.requests[1].query["folder"], "2")
        XCTAssertEqual(data.messages.map(\.type), [Message.typeSent])
    }

    func testSendMessageOldRecipientFormat() async {
        server.certificate = VulcanTestEnv.keyPair.publicPem
        let data = VulcanTestEnv.syncData()
        let recipient = Teacher(profileId: 1, id: 77, name: "Anna", surname: "Nowak", loginId: "12345")
        await assertThrows(.messageSendFailed) {
            try await self.edziennik.sendMessage(data, recipients: [recipient], subject: "a", text: "b")
        }
        XCTAssertTrue(server.requests.isEmpty)
    }

    func testGetRecipientList() async throws {
        server.certificate = VulcanTestEnv.keyPair.publicPem
        let data = VulcanTestEnv.syncData(profile: VulcanTestEnv.profile(messageBox: false))
        try await edziennik.getRecipientList(data)
        XCTAssertEqual(server.paths, ["messagebox", "messagebox/addressbook"])
        XCTAssertEqual(server.requests[1].query["box"], "box-jan")
        XCTAssertEqual(data.teachers.values.compactMap(\.loginId).count, 3)
    }

    // MARK: Wydarzenia i załączniki

    func testGetEvent() async throws {
        let data = VulcanTestEnv.syncData()
        let event = Event(profileId: 1, id: 4001, date: SDate(2026, 12, 14), time: nil, topic: "Zadania", color: nil,
                          type: Event.typeHomework, teacherId: 77, subjectId: 11, teamId: -1, addedDate: 1)
        try await edziennik.getEvent(data, event: event)
        XCTAssertEqual(data.events.first?.id, 4001)
        XCTAssertEqual(data.events.first?.homeworkBody, "")
        XCTAssertEqual(data.events.first?.isDownloaded, true)
        XCTAssertTrue(server.requests.isEmpty)
    }

    func testGetAttachmentOneDrive() async throws {
        var urls: [String] = []
        server.external = { request in
            urls.append(request.url.absoluteString)
            switch request.url.host {
            case "1drv.ms":
                XCTAssertFalse(request.followRedirects)
                return HTTPResponse(status: 302,
                                    headers: ["location": "https://onedrive.live.com/redir?resid=ABC!123&authkey=!XYZ"],
                                    body: Data(), url: request.url)
            case "storage.live.com":
                return HTTPResponse(status: 200, headers: [:], body: Data("%PDF-1.4".utf8), url: request.url)
            default:
                return nil
            }
        }
        let data = VulcanTestEnv.syncData(profile: VulcanTestEnv.profile(id: 99))
        try await edziennik.getAttachment(data, owner: .message(sampleMessage), attachmentId: 1,
                                          attachmentName: "plan lekcji.pdf:https://1drv.ms/b/s!plan")
        XCTAssertEqual(urls, ["https://1drv.ms/b/s!plan", "https://storage.live.com/items/ABC!123?authkey=!XYZ"])
        let file = try XCTUnwrap(data.downloadedFile)
        XCTAssertEqual(file.lastPathComponent, "plan lekcji.pdf")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "%PDF-1.4")
        try? FileManager.default.removeItem(at: file)
    }

    func testGetAttachmentDirect() async throws {
        server.external = { request in
            HTTPResponse(status: 200, headers: [:], body: Data("abc".utf8), url: request.url)
        }
        let data = VulcanTestEnv.syncData(profile: VulcanTestEnv.profile(id: 98))
        try await edziennik.getAttachment(data, owner: .event(sampleEvent), attachmentId: 2, attachmentName: "a.txt:https://example.com/a.txt")
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(data.downloadedFile), encoding: .utf8), "abc")
    }

    func testGetAttachmentInvalidName() async {
        let data = VulcanTestEnv.syncData()
        await assertThrows(.vulcanAttachmentDownload) {
            try await self.edziennik.getAttachment(data, owner: .event(sampleEvent), attachmentId: 1, attachmentName: "bez adresu")
        }
    }
}

private let sampleEvent = Event(profileId: 1, id: 1, date: SDate(2026, 12, 14), time: nil, topic: "", color: nil,
                                type: Event.typeHomework, teacherId: -1, subjectId: -1, teamId: -1, addedDate: 0)
private let sampleMessage = Message(profileId: 1, id: 1, type: Message.typeReceived, subject: "", body: nil, senderId: nil,
                                    addedDate: 0)
