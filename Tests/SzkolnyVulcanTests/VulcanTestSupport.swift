//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Wspólne elementy testów modułu Vulcan: dane testowe (odpowiedzi API Hebe), atrapa serwera
// weryfikująca podpisy zapytań oraz funkcje tworzące profil i dane logowania.
//

import Foundation
import XCTest
import Crypto
import _CryptoExtras
import SzkolnyKit
@testable import SzkolnyVulcan

// MARK: - Dane logowania i profil

enum VulcanTestEnv {
    static let symbol = "powiatwulkanowy"
    static let baseUrl = "https://lekcjaplus.vulcan.net.pl/powiatwulkanowy/"
    static let fullUrl = "https://lekcjaplus.vulcan.net.pl/powiatwulkanowy/000088/"

    /// Klucze z wektorów testowych hebe-jvm.
    static var keyPair: HebeSigner.KeyPair = {
        let key = try! HebeSigner.privateKey(HebeSignerTests.privatePem)
        let publicPem = key.publicKey.derRepresentation.base64EncodedString()
        return HebeSigner.KeyPair(publicPem: publicPem, privatePem: HebeSignerTests.privatePem,
                                  publicHash: HebeSigner.publicHash(publicPem))
    }()

    /// Dane logowania po rejestracji urządzenia.
    static func registeredLoginStore(id: Int = 1) -> LoginStore {
        var store = LoginStore(id: id, type: .vulcan, mode: .vulcanHebe)
        store.putLoginData("apiToken", JSON.object([symbol: "3S1"]))
        store.putLoginData("hebePublicKey", keyPair.publicPem)
        store.putLoginData("hebePrivateKey", keyPair.privatePem)
        store.putLoginData("hebePublicHash", keyPair.publicHash)
        store.putLoginData("deviceId", "0123456789abcdef")
        return store
    }

    /// Dane z formularza logowania.
    static func formLoginStore(id: Int = 5, token: String = "3S1ABCD", symbol: String = " PowiatWulkanowy ",
                               pin: String? = "123456") -> LoginStore {
        var store = LoginStore(id: id, type: .vulcan, mode: .vulcanHebe)
        store.putLoginData("deviceToken", token)
        store.putLoginData("symbol", symbol)
        store.putLoginData("devicePin", pin)
        return store
    }

    static func profile(id: Int = 1, empty: Bool = false, messageBox: Bool = true) -> Profile {
        var p = Profile(id: id, loginStoreId: 1, loginStoreType: .vulcan, name: "Jan Kowalski", subname: nil,
                        studentNameLong: "Jan Kowalski", studentNameShort: "Jan K.", accountName: "Maria Kowalska")
        p.empty = empty
        p.studentClassName = "3Ti"
        p.dateSemester1Start = SDate(2026, 9, 1)
        p.dateSemester2Start = SDate(2027, 2, 1)
        p.dateYearEnd = SDate(2027, 6, 25)
        p.studentSchoolYearStart = 2026
        p.putStudentData("symbol", symbol)
        p.putStudentData("schoolSymbol", "000088")
        p.putStudentData("schoolShort", "ZSE")
        p.putStudentData("schoolName", "powiatwulkanowy_000088")
        p.putStudentData("studentId", 1234)
        p.putStudentData("studentUnitId", 2)
        p.putStudentData("studentConstituentId", 3)
        p.putStudentData("studentLoginId", 1001)
        p.putStudentData("studentSemesterId", 101)
        p.putStudentData("studentSemesterNumber", 1)
        p.putStudentData("semester1Id", 101)
        p.putStudentData("semester2Id", 102)
        p.putStudentData("hebeContext", "Uczen")
        if messageBox {
            p.putStudentData("messageBoxKey", "box-jan")
            p.putStudentData("messageBoxName", "Maria Kowalska - R - (Jan Kowalski) - (ZSE)")
        }
        return p
    }

    static func syncData(profile: Profile? = VulcanTestEnv.profile(), loginStore: LoginStore = registeredLoginStore(),
                         existing: ProfileData? = nil) -> SyncData {
        SyncData(profile: profile, loginStore: loginStore, http: HTTPClient(), existing: existing)
    }

    static func hebe(_ data: SyncData, transport: VulcanTransport? = nil) -> VulcanHebe {
        VulcanHebe(session: VulcanSession(data), transport: transport ?? { request in
            XCTFail("Nieoczekiwane zapytanie: \(request.url)")
            return HTTPResponse(status: 500, headers: [:], body: Data(), url: request.url)
        })
    }

    static func json(_ text: String) -> JSON {
        try! JSON.parse(text)
    }

    static func list(_ text: String) -> [JSON] {
        json(text).arrayValue ?? []
    }
}

// MARK: - Atrapa serwera API Hebe

/// Zapytanie odebrane przez atrapę serwera.
struct HebeRecordedRequest {
    let request: HTTPRequest
    /// Ścieżka od `api/mobile/` (bez parametrów), np. `grade/byPupil`.
    let path: String
    /// Ścieżka z parametrami, bez adresu bazowego (od `api/mobile/`).
    let relativeUrl: String
    let query: [String: String]
    let queryOrder: [String]
    /// Treść zapytania (koperta).
    let body: JSON?
    let rawBody: String?
    var envelope: JSON? { body?["Envelope"] }
}

final class FakeHebeServer: @unchecked Sendable {
    typealias Route = (HebeRecordedRequest) -> HTTPResponse

    var routes: [String: Route] = [:]
    private(set) var requests: [HebeRecordedRequest] = []
    private(set) var signatureFailures: [String] = []
    /// Zarejestrowany certyfikat (klucz publiczny) urządzenia.
    var certificate: String?
    /// Inne adresy (np. reguły routingu, załączniki).
    var external: ((HTTPRequest) -> HTTPResponse?)?

    var paths: [String] { requests.map(\.path) }

    func clearRequests() {
        requests = []
    }

    init(certificate: String? = nil) {
        self.certificate = certificate
    }

    func handle(_ request: HTTPRequest) throws -> HTTPResponse {
        let urlString = request.url.absoluteString
        guard let range = urlString.range(of: "api/mobile/") else {
            if let response = external?(request) { return response }
            XCTFail("Nieoczekiwany adres: \(urlString)")
            return HTTPResponse(status: 404, headers: [:], body: Data(), url: request.url)
        }
        let relativeUrl = String(urlString[range.lowerBound...])
        let components = URLComponents(url: request.url, resolvingAgainstBaseURL: false)
        var query: [String: String] = [:]
        var queryOrder: [String] = []
        for item in components?.queryItems ?? [] {
            query[item.name] = item.value ?? ""
            queryOrder.append(item.name)
        }
        let fullPath = relativeUrl.components(separatedBy: "?")[0]
        let path = String(fullPath.dropFirst("api/mobile/".count))
        let rawBody = request.body.map { String(decoding: $0, as: UTF8.self) }
        let body = request.body.flatMap { try? JSON.parse($0) }

        if path == "register/new", let cert = body?["Envelope"]?.getString("Certificate") {
            certificate = cert
        }
        verify(request, relativeUrl: relativeUrl, rawBody: rawBody, body: body)

        let recorded = HebeRecordedRequest(request: request, path: path, relativeUrl: relativeUrl, query: query,
                                           queryOrder: queryOrder, body: body, rawBody: rawBody)
        requests.append(recorded)
        guard let route = routes[path] else {
            return HTTPResponse(status: 404, headers: [:], body: Data("Not Found".utf8), url: request.url)
        }
        return route(recorded)
    }

    /// Sprawdza nagłówki i podpis zapytania kluczem publicznym z rejestracji.
    private func verify(_ request: HTTPRequest, relativeUrl: String, rawBody: String?, body: JSON?) {
        func fail(_ s: String) { signatureFailures.append("\(relativeUrl): \(s)") }
        let h = request.headers
        if h["User-Agent"] != "Dart/2.10 (dart:io)" { fail("User-Agent") }
        if h["vOS"] != "Android" || h["vAPI"] != "1" || (h["vDeviceModel"] ?? "").isEmpty { fail("nagłówki v*") }
        guard let certificate, let publicDer = Data(base64Encoded: certificate),
              let publicKey = try? _RSA.Signing.PublicKey(derRepresentation: publicDer) else {
            fail("brak certyfikatu")
            return
        }
        let keyId = HebeSigner.publicHash(certificate)
        let expectedCanonical = HebeSigner.javaURLEncode(relativeUrl).lowercased()
        if h["vCanonicalUrl"] != expectedCanonical { fail("vCanonicalUrl \(h["vCanonicalUrl"] ?? "nil")") }
        var signedHeaders = ["vCanonicalUrl"]
        var signed = expectedCanonical
        if let rawBody {
            let digest = Data(SHA256.hash(data: Data(rawBody.utf8))).base64EncodedString()
            if h["Digest"] != "SHA-256=\(digest)" { fail("Digest") }
            signedHeaders.append("Digest")
            signed += digest
            if body?.getString("CertificateId") != keyId { fail("CertificateId") }
        } else if h["Digest"] != nil {
            fail("Digest bez treści")
        }
        signedHeaders.append("vDate")
        guard let vDate = h["vDate"], vDate.hasSuffix(" GMT") else { return fail("vDate") }
        signed += vDate
        guard let signature = h["Signature"],
              let match = signature.firstMatch("^keyId=\"([0-9a-f]+),headers=\"([^\"]+)\",algorithm=\"sha256\",signature=Base64\\(sha256withrsa\\(([A-Za-z0-9+/=]+)\\)\\)$"),
              match.count == 4 else {
            return fail("format Signature: \(h["Signature"] ?? "nil")")
        }
        if match[1] != keyId { fail("keyId") }
        if match[2] != signedHeaders.joined(separator: " ") { fail("headers=\(match[2])") }
        guard let raw = Data(base64Encoded: match[3]),
              publicKey.isValidSignature(_RSA.Signing.RSASignature(rawRepresentation: raw),
                                         for: SHA256.hash(data: Data(signed.utf8)), padding: .insecurePKCS1v1_5) else {
            return fail("nieprawidłowy podpis")
        }
    }

    // MARK: Odpowiedzi

    static func response(_ request: HebeRecordedRequest, envelope: String, code: Int = 0, message: String = "OK",
                         httpStatus: Int = 200) -> HTTPResponse {
        let text = """
        {"Envelope":\(envelope),"EnvelopeType":"IEnumerable`1","InResponseTo":null,"RequestId":"\(UUID().uuidString.lowercased())",\
        "Status":{"Code":\(code),"Message":"\(message)"},"Timestamp":1796637600000,"TimestampFormatted":"2026-12-07 10:00:00"}
        """
        return HTTPResponse(status: httpStatus, headers: ["content-type": "application/json; charset=utf-8"],
                            body: Data(text.utf8), url: request.request.url)
    }

    /// Trasa zwracająca zawsze tę samą kopertę.
    static func envelope(_ envelope: String) -> Route {
        { response($0, envelope: envelope) }
    }

    /// Trasa zwracająca błąd `Status.Code`.
    static func error(_ code: Int, _ message: String, envelope: String = "null") -> Route {
        { response($0, envelope: envelope, code: code, message: message) }
    }

    /// Wszystkie trasy synchronizacji z danymi testowymi.
    func installSyncRoutes(currentSemester: Int = 1) {
        routes["register/hebe"] = FakeHebeServer.envelope(HebeFixtures.students(currentSemester: currentSemester))
        routes["addressbook"] = FakeHebeServer.envelope(HebeFixtures.addressbook)
        routes["schedule/byPupil"] = FakeHebeServer.envelope(HebeFixtures.timetable)
        routes["schedule/changes/byPupil"] = FakeHebeServer.envelope(HebeFixtures.timetableChanges)
        routes["exam/byPupil"] = FakeHebeServer.envelope(HebeFixtures.exams)
        routes["grade/byPupil"] = { request in
            FakeHebeServer.response(request, envelope: request.query["periodId"] == "102"
                ? HebeFixtures.gradesSemester2 : HebeFixtures.grades)
        }
        routes["grade/summary/byPupil"] = FakeHebeServer.envelope(HebeFixtures.gradeSummary)
        routes["homework/byPupil"] = FakeHebeServer.envelope(HebeFixtures.homework)
        routes["note/byPupil"] = FakeHebeServer.envelope(HebeFixtures.notices)
        routes["lesson/byPupil"] = FakeHebeServer.envelope(HebeFixtures.attendance)
        routes["teacher/byPeriod"] = FakeHebeServer.envelope(HebeFixtures.teachers)
        routes["school/lucky"] = FakeHebeServer.envelope(HebeFixtures.luckyNumber)
        routes["messagebox"] = FakeHebeServer.envelope(HebeFixtures.messageBoxes)
        routes["messagebox/addressbook"] = FakeHebeServer.envelope(HebeFixtures.addressbook2)
        routes["messagebox/message/byBox"] = { request in
            FakeHebeServer.response(request, envelope: request.query["folder"] == "2"
                ? HebeFixtures.messagesSent : HebeFixtures.messagesInbox)
        }
        routes["messagebox/message/status"] = FakeHebeServer.envelope("true")
        routes["messagebox/message"] = FakeHebeServer.envelope("true")
        routes["push/all"] = FakeHebeServer.envelope("\"on\"")
    }
}
