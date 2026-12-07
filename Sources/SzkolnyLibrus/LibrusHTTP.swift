//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Warstwa HTTP: `LibrusApi.apiGet`, `LibrusPortal.portalGet`, `LibrusSynergia.synergiaGet`,
// `LibrusMessages.messagesGet` / `sandboxGet` wraz z mapowaniem błędów na `ApiError`.
//

import Foundation
import SzkolnyKit

// MARK: - Mapowanie odpowiedzi (czyste funkcje — testowalne)

enum LibrusResponse {
    /// Obsługa odpowiedzi API Synergii (`api.librus.pl/2.0`).
    static func api(status: Int, body: Data, text: String, ignoreErrors: Set<ErrorCode> = [], tag: String) throws -> JSON {
        if status == 503 {
            throw ApiError(.maintenance, message: "API Librusa jest w trakcie prac technicznych.", response: text, tag: tag)
        }
        let allowed: Set<Int> = [400, 401, 403, 404]
        guard (200..<300).contains(status) || allowed.contains(status) else {
            throw ApiError.fromHTTP(HTTPResponse(status: status, headers: [:], body: body, url: URL(string: LibrusConst.apiURL)!),
                                    tag: tag)
        }
        let json = try? JSON.parse(body)
        if status != 200 {
            var errorText = json?.getString("Code") ?? json?.getString("Message") ?? json?.getString("Status")
            if errorText == nil, json == nil, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errorText = text }
            if errorText == nil, status == 401 { errorText = "Request is denied" }
            if let errorText {
                let code = apiErrorCode(errorText, message: json?.getString("Message"))
                if !ignoreErrors.contains(code) {
                    throw LibrusErrors.error(code, tag: tag, response: text,
                                             message: code == .librusApiOther ? "Błąd API Librusa: \(errorText)" : nil)
                }
            }
        }
        guard let json else {
            throw ApiError(.invalidResponse, response: text, tag: tag)
        }
        return json
    }

    static func apiErrorCode(_ code: String, message: String?) -> ErrorCode {
        switch code {
        case "TokenIsExpired": return .librusApiTokenExpired
        case "Insufficient scopes": return .librusApiInsufficientScopes
        case "Request is denied": return .librusApiAccessDenied
        case "Resource not found": return .librusApiResourceNotFound
        case "NotFound": return .librusApiDataNotFound
        case "AccessDeny":
            return message == "Student timetable is not public" ? .timetableNotPublic : .librusApiResourceAccessDenied
        case "LuckyNumberIsNotActive": return .librusApiLuckyNumberNotActive
        case "NotesIsNotActive": return .librusApiNotesNotActive
        case "InvalidRequest": return .librusApiInvalidRequestParams
        case "Nieprawidłowy węzeł.": return .librusApiIncorrectEndpoint
        case "NoticeboardProblem": return .librusApiNoticeboardProblem
        case "DeviceRegistered": return .librusApiDeviceRegistered
        case "Maintenance": return .maintenance
        default: return .librusApiOther
        }
    }

    /// Obsługa odpowiedzi API Portalu (`portal.librus.pl/api`).
    static func portal(status: Int, body: Data, text: String, tag: String) throws -> JSON {
        let allowed: Set<Int> = [200, 400, 401, 403, 404, 410, 424]
        guard allowed.contains(status) else {
            throw ApiError.fromHTTP(HTTPResponse(status: status, headers: [:], body: body, url: URL(string: LibrusConst.portalURL)!),
                                    tag: tag)
        }
        guard let json = try? JSON.parse(body) else {
            throw ApiError(.invalidResponse, response: text, tag: tag)
        }
        if status != 200 {
            if let errorText = json.getString("reason") ?? json.getString("message") ?? json.getString("hint") ?? json.getString("Code") {
                let code = portalErrorCode(errorText, hint: json.getString("hint"))
                if code == .maintenance {
                    throw ApiError(.maintenance, message: "Portal Librusa jest w trakcie prac technicznych.", response: text, tag: tag)
                }
                throw LibrusErrors.error(code, tag: tag, response: text,
                                         message: code == .librusPortalOther ? "Błąd Portalu Librus: \(errorText)" : nil)
            }
            throw ApiError.fromHTTP(HTTPResponse(status: status, headers: [:], body: body, url: URL(string: LibrusConst.portalURL)!),
                                    tag: tag)
        }
        return json
    }

    static func portalErrorCode(_ code: String, hint: String?) -> ErrorCode {
        switch code {
        case "requires_an_action": return .librusPortalSynergiaDisconnected
        case "Access token is invalid": return .librusPortalAccessDenied
        case "ApiDisabled": return .librusPortalApiDisabled
        case "Account not found": return .librusPortalSynergiaNotFound
        case "Unable to refresh the account": return .maintenance
        default:
            return hint == "Error while decoding to JSON" ? .librusPortalAccessDenied : .librusPortalOther
        }
    }

    /// Błąd wymiany kodu / tokenu odświeżania OAuth Portalu (`portal.librus.pl/oauth2/access_token`).
    static func portalTokenErrorCode(_ code: String) -> ErrorCode {
        switch code {
        case "Authorization code has expired": return .librusPortalCodeExpired
        case "Authorization code has been revoked": return .librusPortalCodeRevoked
        case "Cannot decrypt the refresh token": return .librusPortalRefreshInvalid
        case "Token has been revoked": return .librusPortalRefreshRevoked
        case "Check the `client_id` parameter": return .librusPortalNoClientId
        case "Check the `code` parameter": return .librusPortalNoCode
        case "Check the `refresh_token` parameter": return .librusPortalNoRefresh
        case "Check the `redirect_uri` parameter": return .librusPortalNoRedirect
        case "unsupported_grant_type": return .librusPortalUnsupportedGrant
        case "invalid_client": return .librusPortalInvalidClientId
        default: return .librusPortalLoginOther
        }
    }

    /// Błąd logowania OAuth API (`api.librus.pl/OAuth/Token`).
    static func apiTokenErrorCode(_ code: String) -> ErrorCode {
        switch code {
        case "librus_captcha_needed": return .loginCaptchaRequired
        case "connection_problems": return .librusApiConnectionProblems
        case "invalid_client": return .librusApiInvalidClient
        case "librus_reg_accept_needed": return .librusApiRegAcceptNeeded
        case "librus_change_password_error": return .librusApiChangePasswordError
        case "librus_password_change_required": return .librusApiPasswordChangeRequired
        case "invalid_grant": return .loginInvalidCredentials
        case "invalid_request": return .librusApiInvalidRequest
        default: return .librusApiLoginOther
        }
    }

    /// Sprawdzenie strony Synergii (`LibrusSynergia.synergiaGet`).
    static func synergia(_ text: String, tag: String) throws {
        if text.isEmpty { throw ApiError(.invalidResponse, message: "Pusta odpowiedź Synergii.", tag: tag) }
        if !text.contains("jesteś zalogowany") && !text.contains("Podgląd zadania") {
            let code: ErrorCode
            if text.contains("stop.png") {
                code = .librusSynergiaAccessDenied
            } else if text.contains("Przerwa techniczna") {
                code = .librusSynergiaMaintenance
            } else {
                code = .librusSynergiaOther
            }
            throw LibrusErrors.error(code, tag: tag, response: text,
                                     message: code == .librusSynergiaOther ? "Nieoczekiwana odpowiedź strony Synergii." : nil)
        }
    }

    /// Sprawdzenie odpowiedzi modułu wiadomości (`LibrusMessages.messagesGet`).
    static func messages(_ text: String, tag: String) throws {
        if text.isEmpty { throw ApiError(.invalidResponse, message: "Pusta odpowiedź modułu wiadomości.", tag: tag) }
        let code: ErrorCode?
        if text.contains("<message>Niepoprawny login i/lub hasło.</message>") {
            code = .loginInvalidCredentials
        } else if text.contains("<message>Nie odnaleziono wiadomości.</message>") {
            code = .messageNotFound
        } else if text.contains("stop.png") {
            code = .librusSynergiaAccessDenied
        } else if text.contains("eAccessDeny") {
            code = .librusMessagesAccessDenied
        } else if text.contains("OffLine") {
            code = .librusMessagesMaintenance
        } else if text.contains("<status>error</status>") {
            code = .librusMessagesError
        } else if text.contains("<type>eVarWhitThisNameNotExists</type>") {
            code = .librusMessagesAccessDenied
        } else if text.contains("<error>") {
            code = .librusMessagesOther
        } else {
            code = nil
        }
        if let code {
            throw LibrusErrors.error(code, tag: tag, response: text,
                                     message: [.librusMessagesError, .librusMessagesOther].contains(code)
                                        ? "Błąd modułu wiadomości Librusa." : nil)
        }
    }
}

// MARK: - Żądania

extension LibrusContext {
    /// `LibrusApi.apiGet`
    func apiGet(_ endpoint: String, method: String = "GET", payload: JSON? = nil, ignoreErrors: Set<ErrorCode> = [],
                tag: String) async throws -> JSON {
        let url = "\(LibrusConst.apiURL)/\(endpoint)"
        let headers = ["User-Agent": LibrusConst.userAgent, "Authorization": "Bearer \(apiAccessToken ?? "")"]
        var request: HTTPRequest
        if let payload {
            request = try .postJSON(url, json: payload, method: method, headers: headers)
        } else {
            request = try .get(url, headers: headers)
            request.method = method
            if method == "POST" {
                request.body = Data()
                request.headers["Content-Length"] = "0"
            }
        }
        let response = try await data.http.send(request)
        return try LibrusResponse.api(status: response.status, body: response.body, text: response.text,
                                      ignoreErrors: ignoreErrors, tag: tag)
    }

    /// `LibrusPortal.portalGet`
    func portalGet(_ endpoint: String, tag: String) async throws -> (JSON, HTTPResponse) {
        let headers = ["User-Agent": LibrusConst.userAgent, "Authorization": "Bearer \(portalAccessToken ?? "")"]
        let response = try await data.http.send(.get(LibrusConst.portalURL + endpoint, headers: headers))
        let json = try LibrusResponse.portal(status: response.status, body: response.body, text: response.text, tag: tag)
        return (json, response)
    }

    /// `LibrusSynergia.synergiaGet` — zwraca kod HTML strony.
    func synergiaGet(_ endpoint: String, method: String = "GET", parameters: [(String, String)] = [],
                     tag: String) async throws -> String {
        if let sid = synergiaSessionId, !sid.isEmpty {
            data.http.cookies.set(name: "DZIENNIKSID", value: sid, domain: LibrusConst.synergiaHost)
        }
        let url = "\(LibrusConst.synergiaURL)/\(endpoint)"
        let headers = ["User-Agent": LibrusConst.userAgent]
        let request: HTTPRequest = method == "POST"
            ? try .postForm(url, form: parameters, headers: headers)
            : try .get(url, query: parameters, headers: headers)
        let response = try await data.http.send(request)
        if response.status >= 500 { throw ApiError.fromHTTP(response, tag: tag) }
        let text = response.text
        try LibrusResponse.synergia(text, tag: tag)
        return text
    }

    /// `LibrusSynergia.redirectUrlGet` — zwraca adres z nagłówka `Location`.
    func redirectUrlGet(_ url: String, tag: String) async throws -> String {
        if let sid = synergiaSessionId, !sid.isEmpty {
            data.http.cookies.set(name: "DZIENNIKSID", value: sid, domain: LibrusConst.synergiaHost)
        }
        let response = try await data.http.send(.get(url, headers: ["User-Agent": LibrusConst.userAgent], followRedirects: false))
        guard let location = response.location else {
            throw LibrusErrors.error(.librusSynergiaOther, tag: tag, response: response.text,
                                     message: "Nie udało się pobrać adresu załącznika.")
        }
        return LibrusUtil.resolve(location, relativeTo: response.url)
    }

    private func messagesRequest(_ module: String, parameters: [(String, String)], tag: String) async throws -> String {
        if let sid = messagesSessionId, !sid.isEmpty {
            data.http.cookies.set(name: "DZIENNIKSID", value: sid, domain: LibrusConst.messagesHost)
        }
        let body = LibrusXML.requestBody(parameters)
        let request = HTTPRequest(method: "POST", url: try HTTPRequest.buildURL("\(LibrusConst.messagesURL)/\(module)", query: []),
                                  headers: ["User-Agent": LibrusConst.synergiaUserAgent,
                                            "Content-Type": "application/xml; charset=UTF-8"],
                                  body: Data(body.utf8))
        let response = try await data.http.send(request)
        if response.status >= 500 { throw ApiError.fromHTTP(response, tag: tag) }
        let text = response.text
        try LibrusResponse.messages(text, tag: tag)
        return text
    }

    /// `LibrusMessages.messagesGet` — odpowiedź jako DOM XML.
    func messagesGet(_ module: String, parameters: [(String, String)] = [], tag: String) async throws -> LibrusXMLElement {
        let text = try await messagesRequest(module, parameters: parameters, tag: tag)
        do {
            return try LibrusXML.parse(text)
        } catch {
            throw ApiError(.invalidResponse, message: "Nieprawidłowa odpowiedź XML modułu wiadomości.", response: text, tag: tag)
        }
    }

    /// `LibrusMessages.messagesGetJson` — odpowiedź XML przekonwertowana na JSON.
    func messagesGetJson(_ module: String, parameters: [(String, String)] = [], tag: String) async throws -> JSON {
        LibrusXML.toJSON(try await messagesGet(module, parameters: parameters, tag: tag))
    }

    /// `LibrusMessages.sandboxGet`
    func sandboxGet(_ action: String, parameters: [(String, String)], tag: String) async throws -> JSON {
        let response = try await data.http.send(.postForm(LibrusConst.sandboxURL + action, form: parameters,
                                                          headers: ["User-Agent": LibrusConst.synergiaUserAgent]))
        guard response.isSuccess else { throw ApiError.fromHTTP(response, tag: tag) }
        guard let json = try? JSON.parse(response.body) else {
            throw ApiError(.invalidResponse, response: response.text, tag: tag)
        }
        return json
    }
}
