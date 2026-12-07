//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Testy funkcji pomocniczych modułu Vulcan: adresy API, identyfikator urządzenia, kod QR,
// mapowanie błędów `Status.Code`, parametry list i wybór endpointów.
//

import XCTest
import SzkolnyKit
@testable import SzkolnyVulcan

final class VulcanUtilTests: XCTestCase {
    override func tearDown() {
        VulcanEdziennik.firebaseToken = nil
        super.tearDown()
    }

    // MARK: Moduł

    func testLoginModes() {
        XCTAssertEqual(VulcanEdziennik.loginType, .vulcan)
        XCTAssertEqual(VulcanEdziennik.loginModes.map(\.mode), [.vulcanHebe])
        let fields = VulcanEdziennik.loginModes[0].fields
        XCTAssertEqual(fields.map(\.key), ["deviceToken", "symbol", "devicePin"])
        XCTAssertEqual(fields.last?.kind, .pin)
    }

    // MARK: Identyfikator urządzenia

    func testCrc16() {
        // wartości wyliczone niezależnie (algorytm `String.crc16()` z Androida)
        XCTAssertEqual(VulcanSession.crc16("powiatwulkanowy"), 81924)
        XCTAssertEqual(VulcanSession.crc16("demo"), 67399)
        XCTAssertEqual(VulcanSession.crc16(""), 98303)
    }

    func testBuildDeviceId() {
        XCTAssertEqual(VulcanSession.buildDeviceId(deviceId: "0123456789abcdef", loginStoreId: 1, symbol: "powiatwulkanowy"),
                       "01234567-89ab-cdef-0001-146f72616e7a")
        XCTAssertEqual(VulcanSession.buildDeviceId(deviceId: "abc", loginStoreId: 300, symbol: nil),
                       "00000000-0000-0abc-012c-006f72616e7a")
        // losowy identyfikator urządzenia jest zapamiętywany
        let data = VulcanTestEnv.syncData(loginStore: LoginStore(id: 7, type: .vulcan, mode: .vulcanHebe))
        let session = VulcanSession(data)
        let first = session.buildDeviceId()
        XCTAssertEqual(first, session.buildDeviceId())
        XCTAssertEqual(data.loginStore.getLoginData("deviceId")?.count, 16)
        XCTAssertNotNil(first.firstMatch("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-0007-146f72616e7a$"))
    }

    func testDeviceName() {
        XCTAssertTrue(VulcanSession.deviceName.hasPrefix("Szkolny.eu "))
        XCTAssertTrue(VulcanSession.deviceName.hasSuffix(" - nie usuwać"))
        XCTAssertLessThanOrEqual(VulcanSession.deviceName.count, 50)
    }

    // MARK: Adresy API

    func testBaseUrlByTokenPrefix() {
        XCTAssertEqual(VulcanApi.baseUrl(forTokenPrefix: "3S1"), "https://lekcjaplus.vulcan.net.pl")
        XCTAssertEqual(VulcanApi.baseUrl(forTokenPrefix: "OP1"), "https://uonetplus-komunikacja.eszkola.opolskie.pl")
        XCTAssertEqual(VulcanApi.baseUrl(forTokenPrefix: "FK1"), "http://api.fakelog.cf")
        XCTAssertNil(VulcanApi.baseUrl(forTokenPrefix: "XY1"))
        XCTAssertNil(VulcanApi.baseUrl(forTokenPrefix: nil))
    }

    func testSessionApiUrl() {
        let data = VulcanTestEnv.syncData()
        let session = VulcanSession(data)
        XCTAssertEqual(session.apiUrl, VulcanTestEnv.baseUrl)
        XCTAssertEqual(session.fullApiUrl, VulcanTestEnv.fullUrl)
        // nieznany prefiks — adres zapisany w danych logowania
        data.loginStore.putLoginData("apiToken", JSON.object(["powiatwulkanowy": "XY1"]))
        XCTAssertNil(session.apiUrl)
        data.loginStore.putLoginData("apiUrl", "https://example.vulcan.pl/powiatwulkanowy/")
        XCTAssertEqual(session.apiUrl, "https://example.vulcan.pl/powiatwulkanowy/")
        XCTAssertEqual(session.fullApiUrl, "https://example.vulcan.pl/powiatwulkanowy/000088/")
    }

    func testLoginMapAsJsonString() {
        // Android zapisuje mapy jako JSON w tekście
        var store = LoginStore(id: 1, type: .vulcan, mode: .vulcanHebe)
        store.putLoginData("apiToken", "{\"powiatwulkanowy\":\"3S1\"}")
        let session = VulcanSession(VulcanTestEnv.syncData(loginStore: store))
        XCTAssertEqual(session.apiToken, ["powiatwulkanowy": "3S1"])
        XCTAssertEqual(session.apiUrl, VulcanTestEnv.baseUrl)
    }

    func testCopyFromLoginStore() {
        let data = VulcanTestEnv.syncData(profile: nil, loginStore: VulcanTestEnv.formLoginStore(token: " 3s1abcd "))
        let session = VulcanSession(data)
        session.copyFromLoginStore()
        XCTAssertEqual(session.symbol, "powiatwulkanowy")
        XCTAssertEqual(session.apiToken, ["powiatwulkanowy": "3S1ABCD"])
        XCTAssertEqual(session.apiPin, ["powiatwulkanowy": "123456"])
        XCTAssertNil(data.loginStore.getLoginData("deviceToken"))
        XCTAssertNil(data.loginStore.getLoginData("devicePin"))
        XCTAssertNil(data.loginStore.getLoginData("symbol"))
        XCTAssertEqual(session.apiUrl, VulcanTestEnv.baseUrl)
        XCTAssertFalse(session.isHebeLoginValid())
    }

    func testRoutingRules() {
        let rules = VulcanLoginHebe.parseRoutingRules("""
        3S1,https://lekcjaplus.vulcan.net.pl\r
        XY1, https://example.vulcan.pl/
        niepoprawna linia
        AB1,ftp://x
        """)
        XCTAssertEqual(rules, ["3S1": "https://lekcjaplus.vulcan.net.pl", "XY1": "https://example.vulcan.pl"])
    }

    // MARK: Kod QR

    func testQrDecode() throws {
        try XCTSkipUnless(VulcanQrDecoder.isSupported, "AES wymaga CommonCrypto (platformy Apple)")
        // zaszyfrowane niezależnie: openssl enc -aes-128-ecb -K hex("tDVS4ykCBBAeN33h") | base64
        let qr = "0unXyQkpR8nF2caJnra7iMKh3BfzsM9JNtkXNC3oMqwUh+AeD6qKg9EOWAf+vCMhQxTyGBqMUAaS/PeB0WQFehboGwvRp9cxZGoSUI1+kvhdzGb8rUovarogTVraZwqF"
        let decoded = VulcanEdziennik.decodeQr(qr)
        XCTAssertEqual(decoded, [
            "deviceToken": "3S1ABCD",
            "symbol": "powiatwulkanowy",
            "apiUrl": "https://lekcjaplus.vulcan.net.pl/powiatwulkanowy/",
        ])
        XCTAssertEqual(VulcanQrDecoder.encrypt(
            "CERT#https://lekcjaplus.vulcan.net.pl/powiatwulkanowy/mobile-api#3S1ABCD#ENDCERT"), qr)
        XCTAssertEqual(VulcanQrDecoder.focusFieldName, "devicePin")
    }

    func testQrDecodeInvalid() throws {
        try XCTSkipUnless(VulcanQrDecoder.isSupported, "AES wymaga CommonCrypto (platformy Apple)")
        XCTAssertNil(VulcanEdziennik.decodeQr("nie-base64!"))
        XCTAssertNil(VulcanEdziennik.decodeQr(Data("1234567890abcdef".utf8).base64EncodedString()))
        XCTAssertNil(VulcanEdziennik.decodeQr(VulcanQrDecoder.encrypt("inny tekst")!))
    }

    // MARK: Odpowiedzi i błędy

    private func response(_ body: String, status: Int = 200) -> HTTPResponse {
        HTTPResponse(status: status, headers: [:], body: Data(body.utf8), url: URL(string: "https://x/api/mobile/t")!)
    }

    private func status(_ code: Int, _ message: String = "", envelope: String = "null") -> String {
        "{\"Envelope\":\(envelope),\"Status\":{\"Code\":\(code),\"Message\":\"\(message)\"}}"
    }

    private func errorCode(_ body: String, status: Int = 200) -> ErrorCode? {
        do {
            _ = try VulcanHebe.parseResponse(response(body, status: status), tag: "T")
            return nil
        } catch let e as ApiError {
            return e.code
        } catch {
            return nil
        }
    }

    func testParseResponseSuccess() throws {
        let r = try VulcanHebe.parseResponse(response(status(0, "OK", envelope: "[{\"Id\":1}]")), tag: "T")
        XCTAssertEqual(r.envelope?.arrayValue?.count, 1)
        XCTAssertEqual(r.httpStatus, 200)
        let empty = try VulcanHebe.parseResponse(response(status(0, "OK")), tag: "T")
        XCTAssertNil(empty.envelope)
        let notFound = try VulcanHebe.parseResponse(response("", status: 404), tag: "T", allow404: true)
        XCTAssertEqual(notFound.httpStatus, 404)
        XCTAssertNil(notFound.envelope)
    }

    func testStatusCodeMapping() {
        XCTAssertEqual(errorCode(status(-1, "Błąd")), .vulcanHebeServerError)
        XCTAssertEqual(errorCode(status(100, "Signature")), .vulcanHebeSignatureError)
        XCTAssertEqual(errorCode(status(101, "Payload")), .vulcanHebeInvalidPayload)
        XCTAssertEqual(errorCode(status(106, "Firebase")), .vulcanHebeFirebaseError)
        XCTAssertEqual(errorCode(status(108, "Certificate not found")), .vulcanHebeCertificateGone)
        XCTAssertEqual(errorCode(status(200, "Token not found")), .loginVulcanInvalidToken)
        XCTAssertEqual(errorCode(status(200, "Class not found")), .loginVulcanNoPupils)
        XCTAssertEqual(errorCode(status(200, "Entity not found")), .vulcanHebeEntityNotFound)
        XCTAssertEqual(errorCode(status(201, "Expired")), .loginVulcanExpiredToken)
        XCTAssertEqual(errorCode(status(203, "PIN", envelope: "{\"AvailableRetries\":2}")), .loginVulcanInvalidPin2Remaining)
        XCTAssertEqual(errorCode(status(203, "PIN", envelope: "{\"AvailableRetries\":1}")), .loginVulcanInvalidPin1Remaining)
        XCTAssertEqual(errorCode(status(203, "PIN", envelope: "{\"AvailableRetries\":0}")), .loginVulcanInvalidPin0Remaining)
        XCTAssertEqual(errorCode(status(204, "PIN")), .loginVulcanInvalidPin0Remaining)
        XCTAssertEqual(errorCode(status(999, "?")), .vulcanHebeOther)
        // kody HTTP 400/401/403/503 z treścią JSON
        XCTAssertEqual(errorCode(status(101, "Payload"), status: 400), .vulcanHebeInvalidPayload)
        XCTAssertEqual(errorCode(status(108, "Gone"), status: 401), .vulcanHebeCertificateGone)
        // pozostałe kody HTTP
        XCTAssertEqual(errorCode("", status: 404), .invalidResponse)
        XCTAssertEqual(errorCode("<html>", status: 500), .serverError)
        XCTAssertEqual(errorCode("<html>", status: 503), .maintenance)
        XCTAssertEqual(errorCode("nie JSON"), .invalidResponse)
    }

    func testStatusErrorMessage() {
        do {
            _ = try VulcanHebe.parseResponse(response(status(200, "Nie znaleziono ucznia")), tag: "VulcanHebeGrades")
            XCTFail("Oczekiwano błędu")
        } catch let e as ApiError {
            XCTAssertEqual(e.tag, "VulcanHebeGrades")
            XCTAssertEqual(e.message, "VULCAN®: nie znaleziono bytu (200: Nie znaleziono ucznia)")
            XCTAssertNotNil(e.response)
        } catch {
            XCTFail("\(error)")
        }
    }

    // MARK: Parametry list

    func testFormatLastSyncDate() {
        // czas polski (CET/CEST)
        XCTAssertEqual(VulcanHebe.formatLastSyncDate(1796637600000), "2026-12-07 11:00:00")
        XCTAssertEqual(VulcanHebe.formatLastSyncDate(1788213600000), "2026-09-01 00:00:00")
        XCTAssertEqual(VulcanHebe.formatLastSyncDate(SDate(2026, 9, 1).millis), "2026-09-01 00:00:00")
    }

    func testListQuery() {
        let hebe = VulcanTestEnv.hebe(VulcanTestEnv.syncData())
        let pupil = hebe.listQuery(filterType: .byPupil, dateFrom: SDate(2026, 12, 7), dateTo: SDate(2026, 12, 20),
                                   lastSync: nil, folder: nil, messageBox: nil, params: [("extra", "1")])
        XCTAssertEqual(pupil.map(\.0), ["extra", "unitId", "pupilId", "periodId", "dateFrom", "dateTo", "lastId", "pageSize",
                                        "lastSyncDate"])
        XCTAssertEqual(pupil.map(\.1), ["1", "2", "1234", "101", "2026-12-07", "2026-12-20", "-2147483648", "500",
                                        "2026-09-01 00:00:00"])
        let box = hebe.listQuery(filterType: .byMessageBox, dateFrom: nil, dateTo: nil, lastSync: 1796637600000, folder: 2,
                                 messageBox: nil, params: [])
        XCTAssertEqual(box.map(\.0), ["box", "folder", "lastId", "pageSize", "lastSyncDate"])
        XCTAssertEqual(box.map(\.1), ["box-jan", "2", "-2147483648", "500", "2026-12-07 11:00:00"])
        XCTAssertEqual(hebe.listQuery(filterType: .byPerson, dateFrom: nil, dateTo: nil, lastSync: 0, folder: nil,
                                      messageBox: nil, params: []).first?.1, "1001")
        XCTAssertEqual(hebe.listQuery(filterType: .byPeriod, dateFrom: nil, dateTo: nil, lastSync: 0, folder: nil,
                                      messageBox: nil, params: []).prefix(2).map(\.0), ["periodId", "pupilId"])
    }

    func testEnvelope() throws {
        let hebe = VulcanTestEnv.hebe(VulcanTestEnv.syncData())
        let text = hebe.buildEnvelope(payload: .object([("B", 1), ("A", "x")]), certificateId: "hash", firebaseToken: "fcm",
                                      date: Date(timeIntervalSince1970: 1612818309), requestId: "req")
        XCTAssertEqual(text, "{\"AppName\":\"DzienniczekPlus 2.0\",\"AppVersion\":\"22.09.02 (G)\",\"CertificateId\":\"hash\","
            + "\"Envelope\":{\"B\":1,\"A\":\"x\"},\"FirebaseToken\":\"fcm\",\"API\":1,\"RequestId\":\"req\","
            + "\"Timestamp\":1612818309000,\"TimestampFormatted\":\"2021-02-08 09:05:09\"}")
    }

    func testBuildRequestHeaders() throws {
        try XCTSkipUnless(HebePrivateKey.isSupported, "RSA wymaga frameworka Security (platformy Apple)")
        let data = VulcanTestEnv.syncData()
        let hebe = VulcanHebe(session: VulcanSession(data), transport: { _ in throw ApiError(.unknown) },
                              now: { Date(timeIntervalSince1970: 1612818309) })
        let get = try hebe.buildRequest(tag: "T", endpoint: "api/mobile/grade/byPupil?pupilId=1")
        XCTAssertEqual(get.url.absoluteString, VulcanTestEnv.fullUrl + "api/mobile/grade/byPupil?pupilId=1")
        XCTAssertEqual(get.method, "GET")
        XCTAssertNil(get.body)
        XCTAssertEqual(get.headers["vCanonicalUrl"], "api%2fmobile%2fgrade%2fbypupil%3fpupilid%3d1")
        XCTAssertEqual(get.headers["vDate"], "Mon, 8 Feb 2021 21:05:09 GMT")
        XCTAssertEqual(get.headers["vContext"], "Uczen")
        XCTAssertEqual(get.headers["User-Agent"], "Dart/2.10 (dart:io)")
        XCTAssertNil(get.headers["Digest"])

        let post = try hebe.buildRequest(tag: "T", endpoint: "api/mobile/register/new", method: "POST", payload: "x",
                                         baseUrl: true, firebaseToken: "fcm")
        XCTAssertEqual(post.url.absoluteString, VulcanTestEnv.baseUrl + "api/mobile/register/new")
        let body = try JSON.parse(XCTUnwrap(post.body))
        XCTAssertEqual(body.getString("CertificateId"), VulcanTestEnv.keyPair.publicHash)
        XCTAssertEqual(body.getString("FirebaseToken"), "fcm")
        XCTAssertEqual(body.getString("Envelope"), "x")
        XCTAssertNotNil(body.getString("RequestId")?.firstMatch("^[0-9a-f-]{36}$"))
        XCTAssertTrue(post.headers["Digest"]?.hasPrefix("SHA-256=") ?? false)
        XCTAssertEqual(post.headers["Content-Type"], "application/json; charset=utf-8")

        // brak kluczy — błąd danych logowania
        data.loginStore.removeLoginData("hebePrivateKey")
        XCTAssertThrowsError(try hebe.buildRequest(tag: "T", endpoint: "api/mobile/x")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .loginDataMissing)
        }
    }

    // MARK: Wybór endpointów

    func testSelectEndpointsAll() {
        let data = VulcanTestEnv.syncData()
        let session = VulcanSession(data)
        XCTAssertEqual(VulcanEdziennik.selectEndpoints(session, features: []),
                       [3000, 3010, 3020, 3030, 3040, 3050, 3060, 3070, 3080, 3110, 3200, 3500, 3501, 3510, 3520])
    }

    func testSelectEndpointsFeatures() {
        let data = VulcanTestEnv.syncData()
        let session = VulcanSession(data)
        XCTAssertEqual(VulcanEdziennik.selectEndpoints(session, features: [.grades]),
                       [3000, 3010, 3040, 3050, 3110, 3200, 3500, 3501])
        // szczęśliwy numerek na dziś już jest
        data.luckyNumbers = [LuckyNumber(profileId: 1, date: .today, number: 7)]
        // oceny zsynchronizowane, następna synchronizacja w przyszłości
        data.setSyncNext(VulcanEndpoint.hebeGrades, syncIn: 3600)
        data.setSyncNext(VulcanEndpoint.hebeTeachers, syncIn: SYNC_NEVER)
        XCTAssertEqual(VulcanEdziennik.selectEndpoints(session, features: [.grades, .messagesInbox]),
                       [3000, 3010, 3050, 3500, 3501, 3510])
    }

    func testSelectEndpointsPushConfig() {
        let data = VulcanTestEnv.syncData()
        let session = VulcanSession(data)
        VulcanEdziennik.firebaseToken = "fcm-token"
        XCTAssertTrue(VulcanEdziennik.selectEndpoints(session, features: [.timetable]).contains(3005))
        data.profile?.putStudentData("hebePushToken", "fcm-token")
        XCTAssertFalse(VulcanEdziennik.selectEndpoints(session, features: [.timetable]).contains(3005))
        XCTAssertEqual(session.firebaseToken, "fcm-token")
    }

    func testFirebaseTokenPlaceholder() {
        let data = VulcanTestEnv.syncData()
        let session = VulcanSession(data)
        let token = session.firebaseToken
        XCTAssertTrue(token.contains(":APA91b"))
        XCTAssertEqual(token, VulcanSession(data).firebaseToken)
        XCTAssertFalse(session.shouldConfigurePush)
    }

    func testOneDriveDirectUrl() {
        XCTAssertEqual(VulcanEdziennik.oneDriveDirectUrl("https://onedrive.live.com/redir?resid=ABC!123&authkey=!XYZ&ithint=file"),
                       "https://storage.live.com/items/ABC!123?authkey=!XYZ&ithint=file")
    }

    func testGradeHelpers() {
        XCTAssertEqual(VulcanHebe.formatDecimal(7.5), "7,5")
        XCTAssertEqual(VulcanHebe.formatDecimal(20), "20")
        XCTAssertEqual(VulcanHebe.formatDecimal(1.255), "1,25")
        XCTAssertEqual(VulcanHebe.gradeColor("5"), Int(Int32(bitPattern: 0xff2cbd92)))
        XCTAssertEqual(VulcanHebe.gradeColor("+"), Int(Int32(bitPattern: 0xff3D5F9C)))
    }
}
