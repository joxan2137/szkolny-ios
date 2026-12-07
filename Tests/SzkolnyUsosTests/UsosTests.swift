//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Testy modułu USOS: podpisy OAuth 1.0a (wektory z RFC 5849 / OAuth Core 1.0 / dokumentacji Twittera),
// przebieg logowania OAuth oraz przetwarzanie spreparowanych odpowiedzi USOS API.
//

import XCTest
import SzkolnyKit
@testable import SzkolnyUsos
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - OAuth 1.0a

final class OAuth1SignerTests: XCTestCase {
    /// OAuth Core 1.0, dodatek A.5 (photos.example.net) — powszechnie używany wektor HMAC-SHA1.
    func testOAuthCoreAppendixExample() throws {
        let signer = OAuth1Signer(consumerKey: "dpf43f3p2l4k3l03", consumerSecret: "kd94hf93k423kf44",
                                  token: "nnch734d00sl2jdk", tokenSecret: "pfkkdhi9sl3r4s00")
        let url = try XCTUnwrap(URL(string: "http://photos.example.net/photos?file=vacation.jpg&size=original"))
        let oauth = signer.oauthParameters(nonce: "kllo9940pd9333jh", timestamp: "1191242096")
        let base = OAuth1Signer.signatureBaseString(method: "GET", url: url, parameters: oauth)
        XCTAssertEqual(base, "GET&http%3A%2F%2Fphotos.example.net%2Fphotos&file%3Dvacation.jpg%26oauth_consumer_key%3Ddpf43f3p2l4k3l03%26oauth_nonce%3Dkllo9940pd9333jh%26oauth_signature_method%3DHMAC-SHA1%26oauth_timestamp%3D1191242096%26oauth_token%3Dnnch734d00sl2jdk%26oauth_version%3D1.0%26size%3Doriginal")
        XCTAssertEqual(OAuth1Signer.signature(baseString: base, consumerSecret: "kd94hf93k423kf44", tokenSecret: "pfkkdhi9sl3r4s00"),
                       "tR3+Ty81lMeYAr/Fid0kMTYa/WM=")

        let signed = signer.sign(method: "GET", url: url, parameters: [], nonce: "kllo9940pd9333jh", timestamp: "1191242096")
        XCTAssertEqual(signed.last?.0, "oauth_signature")
        XCTAssertEqual(signed.last?.1, "tR3+Ty81lMeYAr/Fid0kMTYa/WM=")
    }

    /// Przykład z dokumentacji Twitter API („Creating a signature”) — POST z parametrami w ciele.
    func testTwitterDocumentationExample() throws {
        let signer = OAuth1Signer(consumerKey: "xvz1evFS4wEEPTGEFPHBog",
                                  consumerSecret: "kAcSOqF21Fu85e7zjz7ZN2U4ZRhfV3WpwPAoE3Z7kBw",
                                  token: "370773112-GmHxMAgYyLbNEtIKZeRNFsMKPR9EyMZeS9weJAEb",
                                  tokenSecret: "LswwdoUaIvS8ltyTt5jkRh4J50vUPVVHtR2YPi5kE")
        let url = try XCTUnwrap(URL(string: "https://api.twitter.com/1.1/statuses/update.json?include_entities=true"))
        let body = [("status", "Hello Ladies + Gentlemen, a signed OAuth request!")]
        let oauth = signer.oauthParameters(nonce: "kYjzVBB8Y0ZFabxSWbWovY3uYSQ2pTgmZeNu2VS4cg", timestamp: "1318622958")
        let base = OAuth1Signer.signatureBaseString(method: "post", url: url, parameters: body + oauth)
        XCTAssertEqual(base, "POST&https%3A%2F%2Fapi.twitter.com%2F1.1%2Fstatuses%2Fupdate.json&include_entities%3Dtrue%26oauth_consumer_key%3Dxvz1evFS4wEEPTGEFPHBog%26oauth_nonce%3DkYjzVBB8Y0ZFabxSWbWovY3uYSQ2pTgmZeNu2VS4cg%26oauth_signature_method%3DHMAC-SHA1%26oauth_timestamp%3D1318622958%26oauth_token%3D370773112-GmHxMAgYyLbNEtIKZeRNFsMKPR9EyMZeS9weJAEb%26oauth_version%3D1.0%26status%3DHello%2520Ladies%2520%252B%2520Gentlemen%252C%2520a%2520signed%2520OAuth%2520request%2521")
        XCTAssertEqual(OAuth1Signer.signature(baseString: base, consumerSecret: signer.consumerSecret, tokenSecret: signer.tokenSecret),
                       "hCtSmYh+iHYCEqBWrE7C7hYmtUk=")

        let header = signer.authorizationHeader(method: "POST", url: url, parameters: body,
                                                nonce: "kYjzVBB8Y0ZFabxSWbWovY3uYSQ2pTgmZeNu2VS4cg", timestamp: "1318622958")
        XCTAssertTrue(header.hasPrefix("OAuth "))
        XCTAssertTrue(header.contains(#"oauth_signature="hCtSmYh%2BiHYCEqBWrE7C7hYmtUk%3D""#))
        XCTAssertTrue(header.contains(#"oauth_token="370773112-GmHxMAgYyLbNEtIKZeRNFsMKPR9EyMZeS9weJAEb""#))
        XCTAssertFalse(header.contains("realm"))
    }

    /// RFC 5849, 3.4.1.1 — ciąg bazowy z parametrami zapytania, ciała i protokołu (wielokrotne `a3`, puste wartości).
    func testRFC5849SignatureBaseString() throws {
        let url = try XCTUnwrap(URL(string: "http://example.com/request?b5=%3D%253D&a3=a&c%40=&a2=r%20b"))
        let body = OAuth1Signer.parseQuery("c2&a3=2+q")
        XCTAssertEqual(body.map(\.0), ["c2", "a3"])
        XCTAssertEqual(body.map(\.1), ["", "2 q"])
        let oauth = [
            ("oauth_consumer_key", "9djdj82h48djs9d2"),
            ("oauth_token", "kkk9d7dh3k39sjv7"),
            ("oauth_signature_method", "HMAC-SHA1"),
            ("oauth_timestamp", "137131201"),
            ("oauth_nonce", "7d8f3e4a"),
        ]
        XCTAssertEqual(OAuth1Signer.signatureBaseString(method: "POST", url: url, parameters: body + oauth),
                       "POST&http%3A%2F%2Fexample.com%2Frequest&a2%3Dr%2520b%26a3%3D2%2520q%26a3%3Da%26b5%3D%253D%25253D%26c%2540%3D%26c2%3D%26oauth_consumer_key%3D9djdj82h48djs9d2%26oauth_nonce%3D7d8f3e4a%26oauth_signature_method%3DHMAC-SHA1%26oauth_timestamp%3D137131201%26oauth_token%3Dkkk9d7dh3k39sjv7")
    }

    /// RFC 5849, 3.4.1.2 — adres bazowy.
    func testBaseStringURI() throws {
        XCTAssertEqual(OAuth1Signer.baseStringURI(try XCTUnwrap(URL(string: "HTTP://EXAMPLE.COM:80/r%20v/X?id=123"))),
                       "http://example.com/r%20v/X")
        XCTAssertEqual(OAuth1Signer.baseStringURI(try XCTUnwrap(URL(string: "https://www.example.net:8080/?q=1"))),
                       "https://www.example.net:8080/")
        XCTAssertEqual(OAuth1Signer.baseStringURI(try XCTUnwrap(URL(string: "https://usosapps.uw.edu.pl:443/services/users/user"))),
                       "https://usosapps.uw.edu.pl/services/users/user")
    }

    func testPercentEncoding() {
        XCTAssertEqual(OAuth1Signer.percentEncode("Ladies + Gentlemen"), "Ladies%20%2B%20Gentlemen")
        XCTAssertEqual(OAuth1Signer.percentEncode("An encoded string!"), "An%20encoded%20string%21")
        XCTAssertEqual(OAuth1Signer.percentEncode("Dogs, Cats & Mice"), "Dogs%2C%20Cats%20%26%20Mice")
        XCTAssertEqual(OAuth1Signer.percentEncode("☃"), "%E2%98%83")
        XCTAssertEqual(OAuth1Signer.percentEncode("zażółć"), "za%C5%BC%C3%B3%C5%82%C4%87")
        XCTAssertEqual(OAuth1Signer.percentEncode("-._~*'()"), "-._~%2A%27%28%29")
        XCTAssertEqual(OAuth1Signer.percentEncode("a|b[c]"), "a%7Cb%5Bc%5D")
    }

    func testTokenOmittedWhenMissing() throws {
        let signer = OAuth1Signer(consumerKey: "key", consumerSecret: "secret")
        let names = signer.oauthParameters(nonce: "n", timestamp: "1").map(\.0)
        XCTAssertFalse(names.contains("oauth_token"))
        // klucz podpisu: „secret&” (pusty sekret tokenu)
        let base = "GET&x&y"
        XCTAssertEqual(OAuth1Signer.signature(baseString: base, consumerSecret: "secret", tokenSecret: nil),
                       OAuth1Signer.hmacSHA1(base, key: "secret&"))
    }
}

// MARK: - Atrapa serwera USOS

/// Rozbiera nagłówek `Authorization: OAuth …` i sprawdza podpis żądania tak jak serwer.
func usosVerifySignature(_ request: HTTPRequest, consumerSecret: String, tokenSecret: String?) -> Bool {
    guard let auth = request.headers["Authorization"], auth.hasPrefix("OAuth ") else { return false }
    var oauth: [(String, String)] = []
    var signature: String?
    for part in auth.dropFirst(6).components(separatedBy: ", ") {
        let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
        guard kv.count == 2 else { return false }
        let value = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")).removingPercentEncoding ?? ""
        if kv[0] == "oauth_signature" { signature = value } else if kv[0] != "realm" { oauth.append((kv[0], value)) }
    }
    let body = OAuth1Signer.parseQuery(String(decoding: request.body ?? Data(), as: UTF8.self))
    let base = OAuth1Signer.signatureBaseString(method: request.method, url: request.url, parameters: body + oauth)
    return OAuth1Signer.signature(baseString: base, consumerSecret: consumerSecret, tokenSecret: tokenSecret) == signature
}

func usosOAuthParams(_ request: HTTPRequest) -> [String: String] {
    guard let auth = request.headers["Authorization"] else { return [:] }
    var result: [String: String] = [:]
    for part in auth.dropFirst(6).components(separatedBy: ", ") {
        let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
        if kv.count == 2 {
            result[kv[0]] = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")).removingPercentEncoding
        }
    }
    return result
}

func usosBodyParams(_ request: HTTPRequest) -> [String: String] {
    Dictionary(OAuth1Signer.parseQuery(String(decoding: request.body ?? Data(), as: UTF8.self)), uniquingKeysWith: { a, _ in a })
}

final class UsosMockServer: @unchecked Sendable {
    var requests: [HTTPRequest] = []
    /// service (np. `users/user`) → (status, treść)
    var responses: [String: (Int, String)] = [:]
    /// Oczekiwany sekret tokenu dla danej usługi (do weryfikacji podpisu).
    var tokenSecrets: [String: String?] = [:]
    var consumerSecret = "CS"
    var signatureFailures: [String] = []

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        let service = request.url.path.substringAfter("/services/")
        let tokenSecret: String?
        if let secret = tokenSecrets[service] {
            tokenSecret = secret
        } else if let secret = tokenSecrets["*"] {
            tokenSecret = secret
        } else {
            tokenSecret = nil
        }
        if !usosVerifySignature(request, consumerSecret: consumerSecret, tokenSecret: tokenSecret) {
            signatureFailures.append(service)
        }
        let (status, body) = responses[service] ?? (404, #"{"message": "Not found", "error": "method_not_found"}"#)
        return HTTPResponse(status: status, headers: [:], body: Data(body.utf8), url: request.url)
    }

    func services() -> [String] { requests.map { $0.url.path.substringAfter("/services/") } }
}

// MARK: - Fixtures

enum UsosFixtures {
    static let requestToken = "oauth_token=RT&oauth_token_secret=RTS&oauth_callback_confirmed=true"
    static let accessToken = "oauth_token=AT&oauth_token_secret=ATS"

    static let user = #"""
    {"id": "123456", "first_name": "ANNA", "last_name": "KOWALSKA", "student_number": "s-98765",
     "student_programmes": [{"id": "5555", "programme": {"id": "WMI-INF", "description": {"pl": "Informatyka", "en": "Computer Science"}}}]}
    """#

    static let userNoProgrammes = #"{"id": "1", "first_name": "A", "last_name": "B", "student_number": null, "student_programmes": []}"#

    static let terms = #"""
    [{"id": "2024Z", "name": {"pl": "Semestr zimowy 2024/25", "en": "Winter 2024/25"}, "order_key": 7, "is_active": false,
      "start_date": "2024-10-01", "finish_date": "2025-02-23"}]
    """#

    static let termsById = #"""
    {"2023Z": {"id": "2023Z", "name": {"pl": "Semestr zimowy 2023/24"}, "order_key": 5, "is_active": false,
               "start_date": "2023-10-01", "finish_date": "2024-02-25"}}
    """#

    static let courses = #"""
    {"course_editions": {"2023Z": [
      {"course_id": "1000-111bAM1", "course_name": {"pl": "Analiza matematyczna I", "en": "Calculus I"}, "user_groups": [
        {"course_unit_id": 111, "group_number": 1, "class_type": {"pl": "Wykład", "en": "Lecture"}, "class_type_id": "WYK",
         "term_id": "2023Z", "lecturers": [{"id": "9001", "first_name": "Jan", "last_name": "Nowak"}]},
        {"course_unit_id": "112", "group_number": 3, "class_type": {"pl": "Ćwiczenia"}, "class_type_id": "CW",
         "term_id": "2023Z", "lecturers": [{"id": "9002", "first_name": "Ewa", "last_name": "Zielińska"}]}
      ]},
      {"course_id": "1000-222PRG", "course_name": {"pl": "Programowanie"}, "user_groups": [
        {"course_unit_id": 221, "group_number": 2, "class_type": {"pl": "Laboratorium"}, "class_type_id": "LAB",
         "term_id": "2023Z", "lecturers": []}
      ]}
    ]}}
    """#

    static let ectsPoints = #"{"2023Z": {"1000-111bAM1": "9.0", "1000-222PRG": "6"}}"#

    static let examReports = #"""
    {"2023Z": {
      "1000-111bAM1": [
        {"id": "501", "type_description": {"pl": "Egzamin"}, "course_unit": {"id": "111", "course_name": {"pl": "Analiza matematyczna I"}},
         "sessions": [
           {"number": 1, "description": {"pl": "Termin 1"}, "issuer_grades": {"value_symbol": "2", "passes": false,
            "counts_into_average": "T", "date_modified": "2024-02-01 12:00:00", "modification_author": {"id": "9001"}, "comment": null}},
           {"number": 2, "description": {"pl": "Termin 2"}, "issuer_grades": {"value_symbol": "3,5", "passes": true,
            "counts_into_average": "T", "date_modified": "2024-02-20 09:30:00", "modification_author": {"id": "9001"}, "comment": "poprawa"}}
         ]},
        {"id": "502", "type_description": {"pl": "Zaliczenie"}, "course_unit": {"id": "112", "course_name": {"pl": "Analiza matematyczna I"}},
         "sessions": [{"number": 1, "description": {"pl": "Termin 1"}, "issuer_grades": null}]}
      ],
      "1000-222PRG": [
        {"id": "601", "type_description": {"pl": "Zaliczenie"}, "course_unit": {"id": "221", "course_name": {"pl": "Programowanie"}},
         "sessions": [{"number": 1, "description": {"pl": "Termin 1"}, "issuer_grades": {"value_symbol": "ZAL", "passes": true,
           "counts_into_average": "N", "date_modified": "2024-01-30 10:00:00", "modification_author": {"id": "9003"}, "comment": null}}]}
      ]
    }}
    """#

    static let timetable = #"""
    [
      {"type": "classgroup2", "start_time": "2024-10-07 08:15:00", "end_time": "2024-10-07 09:45:00", "unit_id": 111,
       "course_id": "1000-111bAM1", "course_name": {"pl": "Analiza matematyczna I"}, "lecturer_ids": [9001],
       "building_id": "2420", "room_number": "1.01", "classtype_id": "WYK", "group_number": 1},
      {"type": "classgroup", "start_time": "2024-10-09 10:15:00", "end_time": "2024-10-09 11:45:00", "unit_id": 112,
       "course_id": "1000-111bAM1", "course_name": {"pl": "Analiza matematyczna I"}, "lecturer_ids": [9002],
       "building_id": "2420", "room_number": "3180", "classtype_id": "CW", "group_number": 3},
      {"type": "meeting", "start_time": "2024-10-08 12:00:00", "end_time": "2024-10-08 13:00:00", "name": {"pl": "Spotkanie"}},
      {"type": "classgroup", "start_time": "2024-10-10 14:00:00", "end_time": "2024-10-10 15:30:00", "unit_id": 331,
       "course_id": "1000-333SEM", "course_name": {"pl": "Seminarium"}, "lecturer_ids": [],
       "building_id": null, "room_number": null, "classtype_id": "SEM", "group_number": 1}
    ]
    """#
}

// MARK: - Testy modułu

final class UsosTests: XCTestCase {
    private let formData: JSONDict = [
        "instanceUrl": "usosapps.example.edu.pl",
        "oauthConsumerKey": " CK ",
        "oauthConsumerSecret": "CS",
    ]

    private var loggedInData: JSONDict {
        [
            "instanceUrl": "https://usosapps.example.edu.pl/",
            "schoolId": "example.edu.pl",
            "oauthConsumerKey": "CK",
            "oauthConsumerSecret": "CS",
            "oauthTokenKey": "AT",
            "oauthTokenSecret": "ATS",
            "oauthTokenIsUser": true,
        ]
    }

    private func makeProfile() -> Profile {
        var p = Profile(id: 1, loginStoreId: 1, loginStoreType: .usos, name: "Anna Kowalska",
                        studentNameLong: "Anna Kowalska", studentNameShort: "Anna K.", studentData: ["studentId": 123456])
        p.empty = false
        p.studentClassName = "WMI-INF"
        return p
    }

    private func makeData(profile: Profile?, loginData: JSONDict, arguments: JSON? = nil) -> SyncData {
        let store = LoginStore(id: 1, type: .usos, mode: .usosOauth, data: loginData)
        return SyncData(profile: profile, loginStore: store, http: HTTPClient(), existing: nil, arguments: arguments)
    }

    private func makeEdziennik(_ server: UsosMockServer) -> UsosEdziennik {
        let e = UsosEdziennik()
        e.transport = { try await server.send($0) }
        return e
    }

    func testLoginModes() {
        XCTAssertEqual(UsosEdziennik.loginType, .usos)
        let mode = UsosEdziennik.loginModes.first
        XCTAssertEqual(mode?.mode, .usosOauth)
        XCTAssertEqual(mode?.fields.map(\.key), ["instanceUrl", "oauthConsumerKey", "oauthConsumerSecret"])
        XCTAssertTrue(mode?.description?.contains("/developers/") ?? false)
        XCTAssertEqual(mode?.oauthCallbackPrefix, "szkolny://usos-oauth")
    }

    func testInstanceUrlNormalization() {
        XCTAssertEqual(UsosData.normalizeInstanceUrl("usosapps.uw.edu.pl"), "https://usosapps.uw.edu.pl/")
        XCTAssertEqual(UsosData.normalizeInstanceUrl(" HTTPS://USOSAPPS.UW.EDU.PL "), "https://usosapps.uw.edu.pl/")
        XCTAssertEqual(UsosData.normalizeInstanceUrl("https://usosapps.uw.edu.pl/services/users/user?x=1"), "https://usosapps.uw.edu.pl/")
        XCTAssertEqual(UsosData.normalizeInstanceUrl("https://usosapps.uw.edu.pl/developers/"), "https://usosapps.uw.edu.pl/")
        XCTAssertEqual(UsosData.normalizeInstanceUrl("https://usos.example.com:8443/api"), "https://usos.example.com:8443/api/")
        XCTAssertNil(UsosData.normalizeInstanceUrl(""))
        XCTAssertNil(UsosData.normalizeInstanceUrl("localhost"))
        XCTAssertEqual(UsosData.schoolId(fromInstanceUrl: "https://usosapps.uw.edu.pl/"), "uw.edu.pl")
        XCTAssertEqual(UsosData.studentNumber("s-98765"), 98765)
        XCTAssertNil(UsosData.studentNumber("brak"))
    }

    // MARK: OAuth — krok 1: token żądania i autoryzacja w przeglądarce

    func testFirstLoginRequiresBrowserAuthorization() async throws {
        let server = UsosMockServer()
        server.responses["oauth/request_token"] = (200, UsosFixtures.requestToken)
        server.tokenSecrets["oauth/request_token"] = .some(nil)
        let data = makeData(profile: nil, loginData: formData)

        do {
            try await makeEdziennik(server).firstLogin(data)
            XCTFail("oczekiwano loginUserActionRequired")
        } catch let error as ApiError {
            XCTAssertEqual(error.code, .loginUserActionRequired)
            guard case let .oauth(url, scheme, loginData)? = error.userAction else {
                return XCTFail("brak akcji OAuth")
            }
            XCTAssertEqual(url, "https://usosapps.example.edu.pl/services/oauth/authorize?interactivity=confirm_user&oauth_token=RT")
            XCTAssertEqual(scheme, "szkolny")
            XCTAssertEqual(loginData.getString("oauthTokenKey"), "RT")
            XCTAssertEqual(loginData.getString("oauthTokenSecret"), "RTS")
            XCTAssertEqual(loginData.getBoolean("oauthTokenIsUser"), false)
            XCTAssertEqual(loginData.getString("instanceUrl"), "https://usosapps.example.edu.pl/")
            XCTAssertEqual(loginData.getString("schoolId"), "example.edu.pl")
            XCTAssertEqual(loginData.getString("oauthConsumerKey"), "CK")
        }

        XCTAssertEqual(server.services(), ["oauth/request_token"])
        XCTAssertEqual(server.signatureFailures, [])
        let request = try XCTUnwrap(server.requests.first)
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.url.absoluteString, "https://usosapps.example.edu.pl/services/oauth/request_token")
        XCTAssertEqual(String(decoding: request.body ?? Data(), as: UTF8.self),
                       "oauth_callback=szkolny%3A%2F%2Fusos-oauth&scopes=offline_access%7Cstudies%7Cgrades%7Cevents")
        let oauth = usosOAuthParams(request)
        XCTAssertEqual(oauth["oauth_consumer_key"], "CK")
        XCTAssertEqual(oauth["oauth_signature_method"], "HMAC-SHA1")
        XCTAssertEqual(oauth["oauth_version"], "1.0")
        XCTAssertNil(oauth["oauth_token"])
        XCTAssertNotNil(oauth["oauth_nonce"])
        XCTAssertEqual(request.headers["Content-Type"], "application/x-www-form-urlencoded")
    }

    // MARK: OAuth — krok 2: powrót z przeglądarki, token dostępu, profil

    func testFirstLoginCompletesWithCallback() async throws {
        let server = UsosMockServer()
        server.responses["oauth/access_token"] = (200, UsosFixtures.accessToken)
        server.responses["users/user"] = (200, UsosFixtures.user)
        server.tokenSecrets["oauth/access_token"] = "RTS"
        server.tokenSecrets["users/user"] = "ATS"

        var loginData = formData
        loginData["instanceUrl"] = "https://usosapps.example.edu.pl/"
        loginData["oauthTokenKey"] = "RT"
        loginData["oauthTokenSecret"] = "RTS"
        loginData["oauthTokenIsUser"] = false
        loginData["oauthCallbackUrl"] = "szkolny://usos-oauth?oauth_token=RT&oauth_verifier=12345678"
        let data = makeData(profile: nil, loginData: loginData)

        try await makeEdziennik(server).firstLogin(data)

        XCTAssertEqual(server.services(), ["oauth/access_token", "users/user"])
        XCTAssertEqual(server.signatureFailures, [])
        XCTAssertEqual(usosOAuthParams(server.requests[0])["oauth_token"], "RT")
        XCTAssertEqual(usosBodyParams(server.requests[0])["oauth_verifier"], "12345678")
        XCTAssertEqual(usosOAuthParams(server.requests[1])["oauth_token"], "AT")
        XCTAssertEqual(usosBodyParams(server.requests[1])["fields"],
                       "id|first_name|last_name|student_number|student_programmes[programme[id]]")

        XCTAssertEqual(data.loginStore.getLoginData("oauthTokenKey"), "AT")
        XCTAssertEqual(data.loginStore.getLoginData("oauthTokenSecret"), "ATS")
        XCTAssertEqual(data.loginStore.getLoginData("oauthTokenIsUser", default: false), true)
        XCTAssertNil(data.loginStore.data["oauthCallbackUrl"])

        let profile = try XCTUnwrap(data.firstLoginProfiles.first)
        XCTAssertEqual(profile.loginStoreType, .usos)
        XCTAssertEqual(profile.name, "Anna Kowalska")
        XCTAssertEqual(profile.studentNameShort, "Anna K.")
        XCTAssertEqual(profile.subname, "example.edu.pl")
        XCTAssertNil(profile.accountName)
        XCTAssertEqual(profile.getStudentData("studentId", default: 0), 123456)
        XCTAssertEqual(profile.studentNumber, 98765)
        XCTAssertEqual(profile.studentClassName, "WMI-INF")
        XCTAssertEqual(profile.userCode, "example.edu.pl:98765")
        XCTAssertEqual(profile.schoolType, .university)
    }

    func testCallbackWithDifferentTokenFails() async {
        let server = UsosMockServer()
        var loginData = formData
        loginData["oauthTokenKey"] = "RT"
        loginData["oauthTokenSecret"] = "RTS"
        loginData["oauthCallbackUrl"] = "szkolny://usos-oauth?oauth_token=OTHER&oauth_verifier=1"
        let data = makeData(profile: nil, loginData: loginData)
        do {
            try await makeEdziennik(server).firstLogin(data)
            XCTFail("oczekiwano błędu")
        } catch {
            XCTAssertEqual((error as? ApiError)?.code, .usosOauthGotDifferentToken)
        }
        XCTAssertTrue(server.requests.isEmpty)
        XCTAssertNil(data.loginStore.data["oauthCallbackUrl"], "adres przekierowania jest jednorazowy")
    }

    func testCallbackWithoutVerifierFails() async {
        let server = UsosMockServer()
        var loginData = formData
        loginData["oauthTokenKey"] = "RT"
        loginData["oauthTokenSecret"] = "RTS"
        let data = makeData(profile: nil, loginData: loginData,
                            arguments: ["oauthCallbackUrl": "szkolny://usos-oauth?oauth_token=RT"])
        do {
            try await makeEdziennik(server).firstLogin(data)
            XCTFail("oczekiwano błędu")
        } catch {
            XCTAssertEqual((error as? ApiError)?.code, .usosOauthIncompleteResponse)
        }
    }

    func testInvalidConsumerKey() async {
        let server = UsosMockServer()
        server.responses["oauth/request_token"] = (401, "Invalid consumer")
        let data = makeData(profile: nil, loginData: formData)
        do {
            try await makeEdziennik(server).firstLogin(data)
            XCTFail("oczekiwano błędu")
        } catch {
            XCTAssertEqual((error as? ApiError)?.code, .loginInvalidCredentials)
        }
        XCTAssertEqual(server.requests.count, 1)
    }

    func testMissingFormData() async {
        let data = makeData(profile: nil, loginData: ["instanceUrl": "https://usosapps.example.edu.pl/"])
        do {
            try await UsosEdziennik().firstLogin(data)
            XCTFail("oczekiwano błędu")
        } catch {
            XCTAssertEqual((error as? ApiError)?.code, .loginDataMissing)
        }
    }

    func testFirstLoginWithoutProgrammes() async {
        let server = UsosMockServer()
        server.responses["users/user"] = (200, UsosFixtures.userNoProgrammes)
        server.tokenSecrets["*"] = "ATS"
        let data = makeData(profile: nil, loginData: loggedInData)
        do {
            try await makeEdziennik(server).firstLogin(data)
            XCTFail("oczekiwano błędu")
        } catch {
            XCTAssertEqual((error as? ApiError)?.code, .usosNoStudentProgrammes)
        }
    }

    // MARK: Synchronizacja

    func testEndpointSelection() {
        let data = makeData(profile: makeProfile(), loginData: loggedInData)
        XCTAssertEqual(UsosFeatures.endpoints(for: [], data: data), [7000, 7010, 7020, 7030, 7040, 7050])
        XCTAssertEqual(UsosFeatures.endpoints(for: [.timetable], data: data), [7000, 7010, 7020, 7030])
        data.setSyncNext(7000, syncIn: 4 * 86400)
        data.setSyncNext(7010, syncIn: 2 * 86400)
        data.setSyncNext(7020, syncIn: 2 * 86400)
        data.setSyncNext(7030, syncIn: SYNC_ALWAYS)
        data.setSyncNext(7040, syncIn: 2 * 86400)
        XCTAssertEqual(UsosFeatures.endpoints(for: [.timetable], data: data), [7030])
        XCTAssertEqual(UsosFeatures.endpoints(for: [.grades], data: data), [7050])
        XCTAssertEqual(UsosFeatures.endpoints(for: [], data: data), [7030, 7050])
    }

    func testFullSync() async throws {
        let server = UsosMockServer()
        server.tokenSecrets["*"] = "ATS"
        server.responses["users/user"] = (200, UsosFixtures.user)
        server.responses["terms/search"] = (200, UsosFixtures.terms)
        server.responses["terms/terms"] = (200, UsosFixtures.termsById)
        server.responses["courses/user"] = (200, UsosFixtures.courses)
        server.responses["tt/user"] = (200, UsosFixtures.timetable)
        server.responses["courses/user_ects_points"] = (200, UsosFixtures.ectsPoints)
        server.responses["examrep/user2"] = (200, UsosFixtures.examReports)
        let data = makeData(profile: makeProfile(), loginData: loggedInData, arguments: ["weekStart": "2024-10-07"])

        try await makeEdziennik(server).sync(data, features: [])

        XCTAssertEqual(data.warnings.map(\.description), [])
        XCTAssertEqual(server.signatureFailures, [])
        XCTAssertEqual(server.services(), ["users/user", "terms/search", "courses/user", "tt/user",
                                           "courses/user_ects_points", "examrep/user2", "terms/terms"])
        XCTAssertTrue(server.requests.allSatisfy { usosOAuthParams($0)["oauth_token"] == "AT" })

        // parametry żądań
        let ttParams = usosBodyParams(server.requests[3])
        XCTAssertEqual(ttParams["start"], "2024-10-07")
        XCTAssertEqual(ttParams["days"], "7")
        XCTAssertEqual(usosBodyParams(server.requests[2])["active_terms_only"], "false")
        XCTAssertEqual(usosBodyParams(server.requests[1])["query"], String(SDate.today.year))
        XCTAssertEqual(usosBodyParams(server.requests[6])["term_ids"], "2023Z")
        XCTAssertEqual(usosBodyParams(server.requests[5])["fields"], UsosFields.examReports)

        // dane studenta
        let profile = try XCTUnwrap(data.profile)
        XCTAssertEqual(profile.studentNameLong, "Anna Kowalska")
        XCTAssertEqual(profile.studentNumber, 98765)
        XCTAssertEqual(profile.studentClassName, "WMI-INF")
        XCTAssertEqual(profile.userCode, "example.edu.pl:98765")
        XCTAssertEqual(data.usosStudentId, 123456)
        let teamClass = try XCTUnwrap(data.teamClass)
        XCTAssertEqual(teamClass.name, "WMI-INF")
        XCTAssertEqual(teamClass.code, "example.edu.pl:5555:WMI-INF")

        // cykle dydaktyczne (z wyszukiwania i dociągnięte brakujące)
        XCTAssertEqual(data.usosTermNames, ["2024Z": "7$Semestr zimowy 2024/25", "2023Z": "5$Semestr zimowy 2023/24"])

        // zespoły, nauczyciele i kategorie ocen
        XCTAssertEqual(data.teams[111]?.name, "WMI-INF Analiza matematyczna I (WYK1)")
        XCTAssertEqual(data.teams[111]?.code, "example.edu.pl:2023Z:1000-111bAM1 WYK1")
        XCTAssertEqual(data.teams[111]?.teacherId, 9001)
        XCTAssertEqual(data.teams[112]?.teacherId, 9002)
        XCTAssertEqual(data.teams[221]?.teacherId, -1)
        XCTAssertEqual(data.teachers[9001]?.fullName, "Jan Nowak")
        XCTAssertEqual(data.teachers[9002]?.fullName, "Ewa Zielińska")
        let category = try XCTUnwrap(data.gradeCategory(111, type: GradeCategory.typeNormal))
        XCTAssertEqual(category.text, "1000-111bAM1")
        XCTAssertEqual(category.columns, ["Wykład"])
        XCTAssertEqual(category.weight, 9, "waga = punkty ECTS")
        XCTAssertEqual(data.gradeCategory(112, type: GradeCategory.typeNormal)?.weight, 9)
        XCTAssertEqual(data.gradeCategory(221, type: GradeCategory.typeNormal)?.weight, 6)

        // plan zajęć
        let lessons = data.lessons.filter { $0.type == Lesson.typeNormal }
        XCTAssertEqual(lessons.count, 3)
        let lecture = lessons[0]
        XCTAssertEqual(lecture.date, SDate(2024, 10, 7))
        XCTAssertEqual(lecture.startTime, STime(8, 15))
        XCTAssertEqual(lecture.endTime, STime(9, 45))
        XCTAssertEqual(lecture.teacherId, 9001)
        XCTAssertEqual(lecture.teamId, 111)
        XCTAssertEqual(lecture.classroom, "Sala 1.01 / bud. 2420 (WYK1)")
        XCTAssertEqual(lecture.color, Colors.argb(0x0d6091))
        XCTAssertEqual(data.subjects[lecture.subjectId ?? -1]?.longName, "Analiza matematyczna I")
        XCTAssertEqual(data.subjects[lecture.subjectId ?? -1]?.shortName, "1000-111bAM1")
        XCTAssertEqual(lessons[1].color, Colors.argb(0x54306e))
        XCTAssertEqual(lessons[2].color, Colors.argb(0x1e5128))
        XCTAssertEqual(lessons[2].classroom, "(SEM1)")
        XCTAssertEqual(lessons[2].teacherId, -1)
        let noLessons = data.lessons.filter { $0.type == Lesson.typeNoLessons }.compactMap(\.date)
        XCTAssertEqual(noLessons, [SDate(2024, 10, 8), SDate(2024, 10, 11), SDate(2024, 10, 12), SDate(2024, 10, 13)])
        XCTAssertTrue(data.toRemove.contains(.timetableBetween(SDate(2024, 10, 7), SDate(2024, 10, 13))))

        // oceny
        let grades = Dictionary(uniqueKeysWithValues: data.grades.map { ($0.id, $0) })
        XCTAssertEqual(Set(grades.keys), [5011, 5012, 5020, 6011])
        let first = try XCTUnwrap(grades[5011])
        XCTAssertEqual(first.name, "2")
        XCTAssertEqual(first.value, 2)
        XCTAssertEqual(first.weight, 0, "ocena poprawiona traci wagę")
        XCTAssertEqual(first.parentId, 5012)
        XCTAssertEqual(first.color, UsosExamReports.colorFailed)
        XCTAssertEqual(first.category, "Egzamin")
        XCTAssertEqual(first.description, "Wykład - Termin 1")
        XCTAssertEqual(first.comment, "2023Z")
        XCTAssertEqual(first.teacherId, 9001)
        XCTAssertEqual(first.addedDate, SDate(2024, 2, 1).combine(with: STime(12, 0)))
        let retake = try XCTUnwrap(grades[5012])
        XCTAssertEqual(retake.value, 3.5)
        XCTAssertEqual(retake.weight, 9)
        XCTAssertTrue(retake.isImprovement)
        XCTAssertEqual(retake.color, UsosExamReports.colorPassed)
        XCTAssertEqual(retake.description, "Wykład - Termin 2 - poprawa")
        let empty = try XCTUnwrap(grades[5020])
        XCTAssertEqual(empty.type, Grade.typeNoGrade)
        XCTAssertEqual(empty.name, "...")
        XCTAssertEqual(empty.description, "Ćwiczenia")
        XCTAssertEqual(empty.addedDate, 0)
        let pass = try XCTUnwrap(grades[6011])
        XCTAssertEqual(pass.name, "ZAL")
        XCTAssertEqual(pass.weight, 0, "counts_into_average = N")
        XCTAssertEqual(data.subjects[pass.subjectId]?.longName, "Programowanie")
        XCTAssertTrue(data.toRemove.contains(.gradesAll))
        let emptyMeta = data.metadata.first { $0.thingType == .grade && $0.thingId == 5020 }
        XCTAssertEqual(emptyMeta?.seen, true)
        XCTAssertEqual(data.metadata.first { $0.thingId == 5012 }?.seen, false)

        // liczniki
        let now = currentTimeMillis()
        XCTAssertEqual(data.endpointTimers[7030]?.nextSync, SYNC_ALWAYS)
        XCTAssertEqual(data.endpointTimers[7050]?.nextSync, SYNC_ALWAYS)
        XCTAssertGreaterThan(data.endpointTimers[7000]?.nextSync ?? 0, now + 3 * 86_400_000)
        XCTAssertGreaterThan(data.endpointTimers[7010]?.nextSync ?? 0, now + 86_400_000)
        XCTAssertGreaterThan(data.endpointTimers[7020]?.nextSync ?? 0, now + 86_400_000)
        XCTAssertGreaterThan(data.endpointTimers[7040]?.nextSync ?? 0, now + 86_400_000)

        // scalenie z zapisanymi danymi
        var stored = ProfileData(profileId: 1)
        stored.apply(data)
        XCTAssertEqual(stored.grades.count, 4)
        XCTAssertEqual(stored.lessons(on: SDate(2024, 10, 9)).count, 1)
    }

    func testSyncEndpointErrorIsWarning() async throws {
        let server = UsosMockServer()
        server.tokenSecrets["*"] = "ATS"
        server.responses["tt/user"] = (200, UsosFixtures.timetable)
        server.responses["users/user"] = (500, #"{"message": "Internal error"}"#)
        server.responses["terms/search"] = (200, "[]")
        server.responses["courses/user"] = (200, #"{"course_editions": {}}"#)
        let data = makeData(profile: makeProfile(), loginData: loggedInData, arguments: ["weekStart": "2024-10-07"])

        try await makeEdziennik(server).sync(data, features: [.timetable])

        XCTAssertEqual(server.services(), ["users/user", "terms/search", "courses/user", "tt/user"])
        XCTAssertEqual(data.warnings.map(\.code), [.serverError, .usosApiIncompleteResponse])
        XCTAssertEqual(data.warnings.first?.message, "USOS: Internal error")
        XCTAssertEqual(data.lessons.filter { $0.type == Lesson.typeNormal }.count, 3)
    }

    func testSyncUnauthorizedRestartsAuthorization() async throws {
        let server = UsosMockServer()
        server.responses["users/user"] = (401, #"{"message": "Invalid access token"}"#)
        server.responses["oauth/request_token"] = (200, UsosFixtures.requestToken)
        server.tokenSecrets["users/user"] = "ATS"
        server.tokenSecrets["oauth/request_token"] = .some(nil)
        let data = makeData(profile: makeProfile(), loginData: loggedInData)

        do {
            try await makeEdziennik(server).sync(data, features: [])
            XCTFail("oczekiwano loginUserActionRequired")
        } catch let error as ApiError {
            XCTAssertEqual(error.code, .loginUserActionRequired)
            guard case let .oauth(url, _, _)? = error.userAction else { return XCTFail("brak akcji OAuth") }
            XCTAssertTrue(url.hasSuffix("oauth_token=RT"))
        }
        XCTAssertEqual(server.services(), ["users/user", "oauth/request_token"])
        XCTAssertEqual(server.signatureFailures, [])
        XCTAssertEqual(data.loginStore.getLoginData("oauthTokenKey"), "RT")
        XCTAssertEqual(data.loginStore.getLoginData("oauthTokenIsUser", default: true), false)
    }

    func testSyncResumesWithCallbackArgument() async throws {
        let server = UsosMockServer()
        server.responses["oauth/access_token"] = (200, UsosFixtures.accessToken)
        server.responses["tt/user"] = (200, "[]")
        server.tokenSecrets["oauth/access_token"] = "RTS"
        server.tokenSecrets["tt/user"] = "ATS"
        var loginData = loggedInData
        loginData["oauthTokenKey"] = "RT"
        loginData["oauthTokenSecret"] = "RTS"
        loginData["oauthTokenIsUser"] = false
        let data = makeData(profile: makeProfile(), loginData: loginData,
                            arguments: ["weekStart": "2024-10-07",
                                        "oauthCallbackUrl": "szkolny://usos-oauth?oauth_token=RT&oauth_verifier=V"])
        for id in [7000, 7010, 7020] { data.setSyncNext(id, syncIn: 86400) }

        try await makeEdziennik(server).sync(data, features: [.timetable])

        XCTAssertEqual(server.services(), ["oauth/access_token", "tt/user"])
        XCTAssertEqual(server.signatureFailures, [])
        XCTAssertTrue(data.usosIsApiLoginValid)
        XCTAssertEqual(data.lessons.filter { $0.type == Lesson.typeNoLessons }.count, 7)
    }

    // MARK: Przetwarzanie — przypadki szczególne

    func testTermsSetSemesterDates() throws {
        var profile = makeProfile()
        profile.dateSemester1Start = SDate(2023, 10, 1)
        profile.dateSemester2Start = SDate(2024, 2, 26)
        profile.dateYearEnd = SDate(2024, 9, 30)
        let data = makeData(profile: profile, loginData: loggedInData)
        let terms = try XCTUnwrap(JSON.parse(#"""
        [{"id": "2024Z", "name": {"pl": "Semestr zimowy 2024/25"}, "order_key": 7, "is_active": true,
          "start_date": "2024-10-01", "finish_date": "2025-02-23"},
         {"id": "2024L", "name": {"pl": "Semestr letni 2024/25"}, "order_key": 8, "is_active": true,
          "start_date": "2025-02-24", "finish_date": "2025-09-30"}]
        """#).arrayValue)

        XCTAssertTrue(UsosTerms.process(data, terms: terms, today: SDate(2024, 12, 1)))
        let p = try XCTUnwrap(data.profile)
        XCTAssertEqual(p.dateSemester1Start, SDate(2024, 10, 1))
        XCTAssertEqual(p.dateSemester2Start, SDate(2025, 2, 23))
        XCTAssertEqual(p.dateYearEnd, SDate(2025, 10, 1), "koniec roku przed początkiem semestru → +1 rok")
        XCTAssertEqual(p.studentSchoolYearStart, 2024)
        XCTAssertEqual(data.usosTermNames["2024L"], "8$Semestr letni 2024/25")

        // w semestrze letnim
        XCTAssertTrue(UsosTerms.process(data, terms: terms, today: SDate(2025, 4, 1)))
        XCTAssertEqual(data.profile?.dateSemester2Start, SDate(2025, 2, 24))
        XCTAssertEqual(data.profile?.dateYearEnd, SDate(2025, 9, 30))
    }

    func testTermNamesReadsAndroidStringFormat() {
        var profile = makeProfile()
        profile.studentData["termNames"] = .string(#"{"2023Z":"5$Zima"}"#)
        let data = makeData(profile: profile, loginData: loggedInData)
        XCTAssertEqual(data.usosTermNames, ["2023Z": "5$Zima"])
    }

    func testCoursesWithoutGroupsIsIncomplete() throws {
        let data = makeData(profile: makeProfile(), loginData: loggedInData)
        XCTAssertFalse(UsosCourses.process(data, json: try JSON.parse(#"{"course_editions": {"2023Z": []}}"#)))
        XCTAssertFalse(UsosCourses.process(data, json: try JSON.parse("[]")))
    }

    func testCallbackParsing() {
        let params = UsosLogin.parseCallback("szkolny://usos-oauth?oauth_token=a%2Bb&oauth_verifier=123#frag")
        XCTAssertEqual(params["oauth_token"], "a+b")
        XCTAssertEqual(params["oauth_verifier"], "123")
        XCTAssertTrue(UsosLogin.parseCallback("szkolny://usos-oauth").isEmpty)
    }
}
