//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Klient USOS API — odpowiednik `UsosApi` z aplikacji na Androida: żądania POST podpisywane OAuth 1.0a.
//

import Foundation
import SzkolnyKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Warstwa transportowa (podmieniana w testach).
typealias UsosTransport = (HTTPRequest) async throws -> HTTPResponse

// MARK: - Kody błędów

public extension ErrorCode {
    static let usosOauthGotDifferentToken: ErrorCode = "USOS_OAUTH_GOT_DIFFERENT_TOKEN"
    static let usosOauthIncompleteResponse: ErrorCode = "USOS_OAUTH_INCOMPLETE_RESPONSE"
    static let usosNoStudentProgrammes: ErrorCode = "USOS_NO_STUDENT_PROGRAMMES"
    static let usosApiIncompleteResponse: ErrorCode = "USOS_API_INCOMPLETE_RESPONSE"
    static let usosApiMissingResponse: ErrorCode = "USOS_API_MISSING_RESPONSE"
}

// MARK: - Stałe

enum UsosConst {
    /// Adres przekierowania po autoryzacji (obsługiwany przez aplikację — schemat `szkolny`).
    static let oauthCallbackURL = "szkolny://usos-oauth"
    static let oauthCallbackScheme = "szkolny"
    static let scopes = ["offline_access", "studies", "grades", "events"]

    static let day: Int64 = 24 * 60 * 60

    static let endpointUser = 7000
    static let endpointTerms = 7010
    static let endpointCourses = 7020
    static let endpointTimetable = 7030
    static let endpointEctsPoints = 7040
    static let endpointExamReports = 7050
}

/// Selektory pól (`fields`) zapytań — format `a|b|c[d|e]`.
enum UsosFields {
    static let firstLoginUser = "id|first_name|last_name|student_number|student_programmes[programme[id]]"
    static let user = "id|first_name|last_name|student_number|student_programmes[id|programme[id|description]]"
    static let courses = "course_editions[course_id|course_name|user_groups[course_unit_id|group_number|class_type|class_type_id|term_id|lecturers]]"
    static let timetable = "type|start_time|end_time|unit_id|course_id|course_name|lecturer_ids|building_id|room_number|classtype_id|group_number"
    static let examReports = "id|type_description|course_unit[id|course_name]|sessions[number|description|issuer_grades[value_symbol|passes|counts_into_average|date_modified|modification_author|comment]]"
}

// MARK: - Klient

struct UsosApi {
    let data: SyncData
    let transport: UsosTransport?

    /// Buduje podpisane żądanie `POST <instance>services/<service>` z parametrami w ciele.
    func buildRequest(_ service: String, params: [(String, String)], tag: String,
                      nonce: String = UUID().uuidString,
                      timestamp: String = String(Int64(Foundation.Date().timeIntervalSince1970))) throws -> HTTPRequest {
        guard let base = data.usosInstanceUrl else {
            throw ApiError(.loginDataMissing, message: "Brak adresu serwera USOS API.", tag: tag)
        }
        let urlString = base + "services/" + service
        guard let url = URL(string: urlString) else { throw ApiError(.invalidUrl, message: urlString, tag: tag) }
        let signer = OAuth1Signer(consumerKey: data.usosConsumerKey ?? "", consumerSecret: data.usosConsumerSecret ?? "",
                                  token: data.usosTokenKey, tokenSecret: data.usosTokenSecret)
        let authorization = signer.authorizationHeader(method: "POST", url: url, parameters: params,
                                                       nonce: nonce, timestamp: timestamp)
        return HTTPRequest(method: "POST", url: url, headers: [
            "Authorization": authorization,
            "Content-Type": "application/x-www-form-urlencoded",
        ], body: Data(OAuth1Signer.formEncode(params).utf8), followRedirects: false)
    }

    /// Wykonuje żądanie i obsługuje błędy HTTP. Odpowiedź 401 (token unieważniony) kasuje tokeny
    /// i rozpoczyna ponowną autoryzację (błąd `loginUserActionRequired`).
    func request(_ service: String, params: [(String, String)] = [], tag: String) async throws -> HTTPResponse {
        let request = try buildRequest(service, params: params, tag: tag)
        let response: HTTPResponse
        if let transport {
            response = try await transport(request)
        } else {
            response = try await data.http.send(request)
        }

        switch response.status {
        case 200..<300:
            guard !response.body.isEmpty else {
                throw ApiError(.usosApiMissingResponse, message: "Brakująca odpowiedź serwera USOS.", tag: tag)
            }
            return response
        case 401:
            data.usosTokenKey = nil
            data.usosTokenSecret = nil
            data.usosTokenIsUser = false
            UsosLogin.removeCallback(data)
            if service.hasPrefix("oauth/") {
                throw ApiError(.loginInvalidCredentials,
                               message: "Serwer USOS odrzucił żądanie autoryzacji (HTTP 401). Sprawdź adres serwera oraz klucz i sekret aplikacji (Consumer Key / Consumer Secret), a następnie zaloguj się ponownie.",
                               response: response.text, tag: tag)
            }
            try await UsosLogin.authorize(data, api: self)
        default:
            var error = ApiError.fromHTTP(response, tag: tag)
            if let message = (try? JSON.parse(response.body))?.getString("message")?.notBlankOrNil {
                error.message = "USOS: \(message)"
            } else if response.isRedirect {
                error.message = "Serwer USOS przekierował żądanie (HTTP \(response.status)). Sprawdź adres serwera USOS API."
            }
            throw error
        }
    }

    func requestJSON(_ service: String, params: [(String, String)] = [], tag: String) async throws -> JSON {
        let response = try await request(service, params: params, tag: tag)
        do {
            return try JSON.parse(response.body)
        } catch {
            throw ApiError(.invalidResponse, message: "Nieprawidłowa odpowiedź JSON serwera USOS.", response: response.text, tag: tag)
        }
    }

    func requestPlain(_ service: String, params: [(String, String)] = [], tag: String) async throws -> String {
        try await request(service, params: params, tag: tag).text
    }
}
