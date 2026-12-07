//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiednik `data/VulcanHebe.kt`: podpisane zapytania API Hebe (koperta JSON, nagłówki podpisu,
// obsługa kodów `Status.Code`) oraz wspólne funkcje pomocnicze endpointów.
//

import Foundation
import SzkolnyKit
import _CryptoExtras
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Funkcja wysyłająca zapytanie HTTP (domyślnie `data.http.send`; w testach — atrapa serwera).
typealias VulcanTransport = (HTTPRequest) async throws -> HTTPResponse

/// Odpowiedź API Hebe: zawartość pola `Envelope` (lub `nil`) i kod HTTP.
struct HebeResponse {
    let envelope: JSON?
    let httpStatus: Int
}

final class VulcanHebe {
    static let tag = "VulcanHebe"

    let session: VulcanSession
    let transport: VulcanTransport
    /// Bieżący czas (wstrzykiwany w testach).
    let now: () -> Date

    private var cachedKey: (pem: String, key: _RSA.Signing.PrivateKey)?

    init(session: VulcanSession, transport: VulcanTransport? = nil, now: @escaping () -> Date = { Date() }) {
        self.session = session
        let http = session.data.http
        self.transport = transport ?? { try await http.send($0) }
        self.now = now
    }

    var data: SyncData { session.data }
    var profile: Profile? { data.profile }
    var profileId: Int { data.profileId }

    // MARK: - Funkcje pomocnicze (wspólne dla endpointów)

    /// Czas (ms) z obiektu daty Hebe (`{"Timestamp": …}`).
    func getDateTime(_ json: JSON?, _ key: String, default def: Int64? = nil) -> Int64 {
        json?.getJsonObject(key)?.getLong("Timestamp") ?? def ?? Int64(now().timeIntervalSince1970 * 1000)
    }

    /// Obiekt daty Hebe dla bieżącego czasu.
    func buildDateTime() -> HebeValue {
        let date = now()
        let today = SDate(date: date)
        let time = STime(date: date)
        return .object([
            ("Timestamp", .int(Int64(date.timeIntervalSince1970 * 1000))),
            ("Date", .string(today.stringYmd)),
            ("DateDisplay", .string("\(today.day).\(String(format: "%02d", today.month)).\(today.year)")),
            ("Time", .string("\(time.hour):\(String(format: "%02d:%02d", time.minute, time.second))")),
        ])
    }

    func getDate(_ json: JSON?, _ key: String) -> SDate? {
        SDate.fromYmd(json?.getJsonObject(key)?.getString("Date"))
    }

    /// ID nauczyciela; tworzy nauczyciela, jeśli jeszcze nie istnieje.
    @discardableResult
    func getTeacherId(_ json: JSON?, _ key: String) -> Int64? {
        guard let teacher = json?.getJsonObject(key), let id = teacher.getLong("Id") else { return nil }
        if data.teachers[id] == nil {
            data.teachers[id] = Teacher(profileId: profileId, id: id, name: teacher.getString("Name") ?? "",
                                        surname: teacher.getString("Surname") ?? "")
        }
        return id
    }

    /// Nadawca/odbiorca wiadomości (wpis skrzynki). `loginId` = `GlobalKey;Group;Name` — potrzebne do wysyłania.
    @discardableResult
    func getTeacherRecipient(_ json: JSON) -> Teacher? {
        guard let globalKey = json.getString("GlobalKey") else { return nil }
        if globalKey == session.messageBoxKey { return nil }
        guard var name = json.getString("Name") else { return nil }
        let group = json.getString("Group") ?? "P"
        let loginId = "\(globalKey);\(group);\(name)"
        let pattern = " - \(group) - (\(session.schoolShort ?? "null"))"
        if name.hasSuffix(pattern) {
            name = name.substringBefore(pattern)
        }
        var teacher = data.getTeacherByFirstLast(name, loginId: loginId)
        if teacher.type == 0 {
            // Android: TYPE_OTHER, a następnie (książka adresowa) typ wg grupy — tu od razu wg grupy
            switch group {
            case "P": teacher.setTeacherType(Teacher.typeTeacher) // Pracownik
            case "O": teacher.setTeacherType(Teacher.typeParent) // Opiekun
            case "U": teacher.setTeacherType(Teacher.typeStudent) // Uczeń
            default: teacher.setTeacherType(Teacher.typeOther)
            }
            data.teachers[teacher.id] = teacher
        }
        return teacher
    }

    /// ID przedmiotu; tworzy przedmiot, jeśli jeszcze nie istnieje.
    @discardableResult
    func getSubjectId(_ json: JSON?, _ key: String) -> Int64? {
        guard let subject = json?.getJsonObject(key), let id = subject.getLong("Id") else { return nil }
        if data.subjects[id] == nil {
            data.subjects[id] = Subject(profileId: profileId, id: id, longName: subject.getString("Name") ?? "",
                                        shortName: subject.getString("Kod") ?? "")
        }
        return id
    }

    /// ID zespołu (grupy) — nazwa poprzedzona nazwą klasy.
    func getTeamId(_ json: JSON?, _ key: String) -> Int64? {
        guard let team = json?.getJsonObject(key) else { return nil }
        let teamId = team.getLong("Id")
        let teamName = "\(profile?.studentClassName ?? "") \(team.getString("Shortcut") ?? team.getString("Name") ?? "")"
        return data.getTeam(id: teamId, name: teamName, schoolCode: session.schoolCode ?? "", isTeamClass: false).id
    }

    /// ID zespołu klasy.
    func getClassId(_ json: JSON?, _ key: String) -> Int64? {
        guard let team = json?.getJsonObject(key) else { return nil }
        let teamId = team.getLong("Id")
        let teamName = profile?.studentClassName ?? team.getString("Name") ?? ""
        return data.getTeam(id: teamId, name: teamName, schoolCode: session.schoolCode ?? "", isTeamClass: true).id
    }

    /// Godziny lekcji z obiektu `TimeSlot` (zapisuje je w `data.lessonRanges`).
    @discardableResult
    func getLessonRange(_ json: JSON?, _ key: String) -> LessonRange? {
        guard let slot = json?.getJsonObject(key), let position = slot.getInt("Position"),
              let start = STime.fromHm(slot.getString("Start")), let end = STime.fromHm(slot.getString("End")) else {
            return nil
        }
        let range = LessonRange(profileId: profileId, lessonNumber: position, startTime: start, endTime: end)
        data.lessonRanges[position] = range
        return range
    }

    func getSemester(_ json: JSON?) -> Int {
        guard let periodId = json?.getInt("PeriodId") else { return 1 }
        return periodId == session.semester1Id ? 1 : 2
    }

    func isCurrentYear(_ date: SDate) -> Bool {
        guard let profile else { return false }
        return date >= profile.dateSemester1Start
    }

    func isCurrentYear(millis: Int64) -> Bool {
        guard let profile else { return false }
        return millis >= profile.dateSemester1Start.millis - 7 * 24 * 3600 * 1000
    }

    // MARK: - Zapytania

    private func privateKey(_ pem: String) throws -> _RSA.Signing.PrivateKey {
        if let cachedKey, cachedKey.pem == pem { return cachedKey.key }
        let key = try HebeSigner.privateKey(pem)
        cachedKey = (pem, key)
        return key
    }

    /// `TimestampFormatted`: `yyyy-MM-dd hh:mm:ss` w strefie GMT (godzina 12-godzinna — jak w oryginale).
    static func timestampFormatted(_ date: Date) -> String {
        let c = HebeSigner.gmtCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let hour12 = (c.hour ?? 0) % 12 == 0 ? 12 : (c.hour ?? 0) % 12
        return String(format: "%04d-%02d-%02d %02d:%02d:%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1, hour12,
                      c.minute ?? 0, c.second ?? 0)
    }

    /// Koperta zapytania POST (kolejność kluczy jak w aplikacji na Androida).
    func buildEnvelope(payload: HebeValue, certificateId: String, firebaseToken: String?, date: Date,
                       requestId: String = UUID().uuidString.lowercased()) -> String {
        HebeValue.object([
            ("AppName", .string(VulcanApi.appName)),
            ("AppVersion", .string(VulcanApi.appVersion)),
            ("CertificateId", .string(certificateId)),
            ("Envelope", payload),
            ("FirebaseToken", .string(firebaseToken)),
            ("API", 1),
            ("RequestId", .string(requestId)),
            ("Timestamp", .int(Int64(date.timeIntervalSince1970 * 1000))),
            ("TimestampFormatted", .string(VulcanHebe.timestampFormatted(date))),
        ]).serialized
    }

    /// Buduje podpisane zapytanie. `endpoint` — ścieżka względna (z zapytaniem), np. `api/mobile/grade/byPupil?…`.
    func buildRequest(tag: String, endpoint: String, method: String = "GET", payload: HebeValue? = nil,
                      baseUrl: Bool = false, firebaseToken: String? = nil) throws -> HTTPRequest {
        guard let base = baseUrl ? session.apiUrl : session.fullApiUrl else {
            throw ApiError(.loginDataMissing, message: "Brak adresu API dziennika Vulcan.", tag: tag)
        }
        guard let privatePem = session.hebePrivateKey, let publicHash = session.hebePublicHash else {
            throw ApiError(.loginDataMissing, tag: tag)
        }
        guard let url = URL(string: base + endpoint) else {
            throw ApiError(.invalidUrl, message: base + endpoint, tag: tag)
        }
        let date = now()
        let body = payload.map {
            buildEnvelope(payload: $0, certificateId: publicHash, firebaseToken: firebaseToken ?? session.firebaseToken, date: date)
        }
        let signature: [(String, String)]
        do {
            signature = try HebeSigner.signatureHeaders(keyId: publicHash, privateKey: privateKey(privatePem), body: body,
                                                        requestPath: endpoint, date: date)
        } catch let e as ApiError {
            throw e
        } catch {
            throw ApiError(.loginDataMissing, message: "Nie udało się podpisać zapytania: \(error)", tag: tag)
        }
        var headers: [String: String] = [
            "User-Agent": VulcanApi.userAgent,
            "vOS": "Android",
            "vDeviceModel": VulcanSession.deviceModel,
            "vAPI": "1",
        ]
        if let context = session.hebeContext { headers["vContext"] = context }
        for (k, v) in signature { headers[k] = v }
        if body != nil { headers["Content-Type"] = "application/json; charset=utf-8" }
        return HTTPRequest(method: method, url: url, headers: headers, body: body.map { Data($0.utf8) })
    }

    /// Interpretuje odpowiedź API Hebe (kody HTTP, `Status.Code`) i zwraca `Envelope`.
    static func parseResponse(_ response: HTTPResponse, tag: String, allow404: Bool = false) throws -> HebeResponse {
        if allow404 && response.status == 404 {
            return HebeResponse(envelope: nil, httpStatus: 404)
        }
        // jak na Androidzie: 400, 401, 403 i 503 są interpretowane jako odpowiedź JSON
        let allowed = response.isSuccess || [400, 401, 403, 503].contains(response.status)
        guard allowed else { throw ApiError.fromHTTP(response, tag: tag) }
        guard let json = try? JSON.parse(response.body), json.isObject else {
            if !response.isSuccess { throw ApiError.fromHTTP(response, tag: tag) }
            throw ApiError(.invalidResponse, message: "Pusta odpowiedź serwera Vulcan.", response: response.text, tag: tag)
        }
        let status = json.getJsonObject("Status")
        let statusCode = status?.getInt("Code") ?? 0
        if statusCode != 0 {
            throw statusError(statusCode, message: status?.getString("Message"), json: json, tag: tag)
        }
        let envelope = json["Envelope"]
        return HebeResponse(envelope: (envelope?.isNull ?? true) ? nil : envelope, httpStatus: response.status)
    }

    static func statusError(_ code: Int, message: String?, json: JSON, tag: String) -> ApiError {
        let errorCode: ErrorCode
        switch code {
        case -1: errorCode = .vulcanHebeServerError
        case 100: errorCode = .vulcanHebeSignatureError
        case 101: errorCode = .vulcanHebeInvalidPayload
        case 106: errorCode = .vulcanHebeFirebaseError
        case 108: errorCode = .vulcanHebeCertificateGone
        case 200:
            if message?.contains("Class") == true {
                errorCode = .loginVulcanNoPupils
            } else if message?.contains("Token") == true {
                errorCode = .loginVulcanInvalidToken
            } else {
                errorCode = .vulcanHebeEntityNotFound
            }
        case 201: errorCode = .loginVulcanExpiredToken
        case 203:
            switch json.getJsonObject("Envelope")?.getInt("AvailableRetries") {
            case 2: errorCode = .loginVulcanInvalidPin2Remaining
            case 1: errorCode = .loginVulcanInvalidPin1Remaining
            default: errorCode = .loginVulcanInvalidPin0Remaining
            }
        case 204: errorCode = .loginVulcanInvalidPin0Remaining
        default: errorCode = .vulcanHebeOther
        }
        var text = ApiError.vulcanMessage(errorCode) ?? ""
        if [.vulcanHebeOther, .vulcanHebeServerError, .vulcanHebeEntityNotFound].contains(errorCode) {
            text += " (\(code)\(message.map { ": \($0)" } ?? ""))"
        }
        return ApiError.vulcan(errorCode, message: text, response: json.serializedString(), tag: tag)
    }

    @discardableResult
    func apiRequest(tag: String, endpoint: String, method: String = "GET", payload: HebeValue? = nil,
                    baseUrl: Bool = false, firebaseToken: String? = nil, allow404: Bool = false) async throws -> HebeResponse {
        let request = try buildRequest(tag: tag, endpoint: endpoint, method: method, payload: payload, baseUrl: baseUrl,
                                       firebaseToken: firebaseToken)
        let response = try await transport(request)
        return try VulcanHebe.parseResponse(response, tag: tag, allow404: allow404)
    }

    /// Kodowanie parametrów zapytania jak na Androidzie (`URLEncoder` + `+` → `%20`, klucze bez zmian).
    static func queryString(_ query: [(String, String)]) -> String {
        query.map { "\($0.0)=\(HebeSigner.javaURLEncode($0.1).replacingOccurrences(of: "+", with: "%20"))" }
            .joined(separator: "&")
    }

    @discardableResult
    func apiGet(tag: String, endpoint: String, query: [(String, String)] = [], baseUrl: Bool = false,
                allow404: Bool = false) async throws -> HebeResponse {
        let path = query.isEmpty ? endpoint : "\(endpoint)?\(VulcanHebe.queryString(query))"
        return try await apiRequest(tag: tag, endpoint: path, baseUrl: baseUrl, allow404: allow404)
    }

    @discardableResult
    func apiPost(tag: String, endpoint: String, payload: HebeValue, baseUrl: Bool = false,
                 firebaseToken: String? = nil) async throws -> HebeResponse {
        try await apiRequest(tag: tag, endpoint: endpoint, method: "POST", payload: payload, baseUrl: baseUrl,
                             firebaseToken: firebaseToken)
    }

    /// `lastSyncDate` — czas lokalny (Polska), `yyyy-MM-dd HH:mm:ss`.
    static func formatLastSyncDate(_ millis: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
        let c = schoolCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02d %02d:%02d:%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1, c.hour ?? 0,
                      c.minute ?? 0, c.second ?? 0)
    }

    /// Parametry zapytania listy (`apiGetList`), w kolejności jak na Androidzie.
    func listQuery(filterType: HebeFilterType?, dateFrom: SDate?, dateTo: SDate?, lastSync: Int64?, folder: Int?,
                   messageBox: String?, params: [(String, String)]) -> [(String, String)] {
        var query = params
        switch filterType {
        case .byPupil:
            query.append(("unitId", String(session.studentUnitId)))
            query.append(("pupilId", String(session.studentId)))
            query.append(("periodId", String(session.studentSemesterId)))
        case .byPerson:
            query.append(("loginId", String(session.studentLoginId)))
        case .byPeriod:
            query.append(("periodId", String(session.studentSemesterId)))
            query.append(("pupilId", String(session.studentId)))
        case .byMessageBox:
            query.append(("box", messageBox ?? session.messageBoxKey ?? ""))
        case nil:
            break
        }
        if let dateFrom { query.append(("dateFrom", dateFrom.stringYmd)) }
        if let dateTo { query.append(("dateTo", dateTo.stringYmd)) }
        if let folder { query.append(("folder", String(folder))) }
        query.append(("lastId", "-2147483648")) // tak, to dosłownie Int.MIN_VALUE
        query.append(("pageSize", "500"))
        let since = lastSync ?? profile?.dateSemester1Start.millis ?? 0
        query.append(("lastSyncDate", VulcanHebe.formatLastSyncDate(since)))
        return query
    }

    /// Pobiera listę obiektów (np. ocen). Zwraca pustą listę dla `Envelope: null` (i HTTP 404 przy `allow404`).
    func apiGetList(tag: String, endpoint: String, filterType: HebeFilterType? = nil, dateFrom: SDate? = nil,
                    dateTo: SDate? = nil, lastSync: Int64? = nil, folder: Int? = nil, messageBox: String? = nil,
                    params: [(String, String)] = [], includeFilterType: Bool = true,
                    allow404: Bool = false) async throws -> (list: [JSON], httpStatus: Int) {
        let url = includeFilterType && filterType != nil ? "\(endpoint)/\(filterType!.rawValue)" : endpoint
        let query = listQuery(filterType: filterType, dateFrom: dateFrom, dateTo: dateTo, lastSync: lastSync,
                              folder: folder, messageBox: messageBox, params: params)
        let response = try await apiGet(tag: tag, endpoint: url, query: query, allow404: allow404)
        let list = (response.envelope?.arrayValue ?? []).filter(\.isObject)
        return (list, response.httpStatus)
    }
}
