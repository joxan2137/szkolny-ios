//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Mobidziennik — logowanie (`MobidziennikLoginWeb`, `MobidziennikLoginApi2`) i żądania do strony WWW
// (`MobidziennikWeb.webGet` / `webGetFile`), z ponownym logowaniem po wygaśnięciu sesji.
//

import Foundation
import SzkolnyKit

extension MobidziennikData {
    private static let loginTag = "MobidziennikLoginWeb"
    private static let webTag = "MobidziennikWeb"

    private var webHeaders: [String: String] { ["User-Agent": MobidziennikConst.userAgent] }

    private var nowUnix: Int64 { currentTimeMillis() / 1000 }

    // MARK: - Logowanie WWW

    /// `DataMobidziennik.isWebLoginValid()` (bez wymogu ciasteczka `SERVERID`, którego serwer może nie ustawiać).
    var isWebLoginValid: Bool {
        webSessionExpiry - 30 > nowUnix && webSessionKey != nil && webSessionValue != nil
    }

    func invalidateWebSession() {
        webSessionExpiry = 0
    }

    /// Loguje do strony WWW (`/api/`), jeśli sesja wygasła (lub `force`).
    func loginWeb(force: Bool = false) async throws {
        if !force && isWebLoginValid { return }
        guard serverName != nil, let username, let password else {
            throw ApiError(.loginDataMissing, tag: Self.loginTag)
        }
        data.http.cookies.clear(domain: host)
        let form: [(String, String)] = [
            ("wersja", "20"),
            ("ip", deviceId),
            ("login", username),
            ("haslo", password),
            ("token", ""),
            ("ta_api", MobidziennikConst.apiKey),
        ]
        let response = try await data.http.send(.postForm("\(baseUrl)/api/", form: form, headers: webHeaders))
        try handleLoginResponse(response.text, response: response)
    }

    /// Przetwarza odpowiedź logowania: sprawdza błędy i zapisuje ciasteczka sesji.
    func handleLoginResponse(_ rawText: String, response: HTTPResponse?) throws {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text == "ok" else {
            throw MobidziennikErrors.loginError(text, response: response, tag: Self.loginTag)
        }
        let cookies = hostCookies()
        // ciasteczko sesji PHP ma bardzo długą (losową) nazwę
        guard let session = cookies.first(where: { $0.name.count > 32 }) else {
            throw ApiError(.mobidziennikWebNoSessionId, message: "Brak identyfikatora sesji przy logowaniu.",
                           response: response?.text, tag: Self.loginTag)
        }
        webSessionKey = session.name
        webSessionValue = session.value
        webServerId = cookies.last(where: { $0.name == "SERVERID" })?.value
        webSessionExpiry = nowUnix + MobidziennikConst.sessionLifetime
    }

    private func hostCookies() -> [Cookie] {
        let h = host.lowercased()
        return data.http.cookies.cookies.filter { $0.domain == h || h.hasSuffix("." + $0.domain) }
    }

    /// Przywraca ciasteczka sesji zapisane w danych logowania (jak `cookieJar.set(...)` przed każdym żądaniem).
    private func applySessionCookies() {
        let cookies = hostCookies()
        if let key = webSessionKey, let value = webSessionValue,
           !cookies.contains(where: { $0.name == key && $0.value == value }) {
            data.http.cookies.set(Cookie(name: key, value: value, domain: host, path: "/", hostOnly: true))
        }
        if let server = webServerId, !cookies.contains(where: { $0.name == "SERVERID" && $0.value == server }) {
            data.http.cookies.set(Cookie(name: "SERVERID", value: server, domain: host, path: "/", hostOnly: true))
        }
    }

    /// Po odpowiedzi: jeśli serwer zmienił wartość ciasteczka sesji — zapamiętaj ją.
    private func updateSessionCookies() {
        guard let key = webSessionKey else { return }
        let cookies = hostCookies()
        if let c = cookies.last(where: { $0.name == key }) { webSessionValue = c.value }
        if let c = cookies.last(where: { $0.name == "SERVERID" }) { webServerId = c.value }
    }

    static func isAccessDenied(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines) == "Nie jestes zalogowany" || text.contains("przypomnij_haslo_email")
    }

    // MARK: - Żądania WWW

    /// `webGet`: pobiera stronę jako tekst. Po wykryciu wylogowania loguje ponownie i powtarza żądanie (raz).
    func webGet(_ tag: String, _ endpoint: String, method: String = "GET", parameters: [(String, String)] = [],
                fullUrl: String? = nil) async throws -> String {
        try await loginWeb()
        var attempt = 0
        while true {
            try data.checkCancelled()
            applySessionCookies()
            let url = fullUrl ?? "\(baseUrl)\(endpoint)"
            let request: HTTPRequest = method == "POST"
                ? try .postForm(url, form: parameters, headers: webHeaders)
                : try .get(url, query: parameters, headers: webHeaders)
            let response = try await data.http.send(request)
            let text = response.text
            if Self.isAccessDenied(text) {
                if attempt == 0 {
                    attempt += 1
                    invalidateWebSession()
                    try await loginWeb(force: true)
                    continue
                }
                throw ApiError(.mobidziennikWebAccessDenied, message: "MobiDziennik: brak dostępu (sesja wygasła).",
                               response: text, tag: tag)
            }
            updateSessionCookies()
            guard response.isSuccess else { throw ApiError.fromHTTP(response, tag: tag) }
            if text.isEmpty {
                throw ApiError(.invalidResponse, message: "Pusta odpowiedź serwera MobiDziennika.", tag: tag)
            }
            if text.contains("<h2>Problemy z wydajnością</h2>") {
                throw ApiError(.mobidziennikWebServerProblem,
                               message: "MobiDziennik: problemy z wydajnością serwerów. Spróbuj ponownie później.",
                               response: text, tag: tag)
            }
            extractLuckyNumber(text)
            return text
        }
    }

    /// `webGetFile`: pobiera plik (załącznik) i zapisuje go w katalogu tymczasowym.
    func webGetFile(_ tag: String, _ endpoint: String, fileName: String) async throws -> URL {
        try await loginWeb()
        var attempt = 0
        while true {
            try data.checkCancelled()
            applySessionCookies()
            let response = try await data.http.send(.get("\(baseUrl)\(endpoint)", headers: webHeaders))
            let contentType = response.header("content-type")?.lowercased() ?? ""
            if contentType.contains("text/html") || response.body.count < 2048 {
                let text = response.text
                if Self.isAccessDenied(text) {
                    if attempt == 0 {
                        attempt += 1
                        invalidateWebSession()
                        try await loginWeb(force: true)
                        continue
                    }
                    throw ApiError(.mobidziennikWebAccessDenied, message: "MobiDziennik: brak dostępu (sesja wygasła).",
                                   response: text, tag: tag)
                }
            }
            updateSessionCookies()
            guard response.isSuccess else {
                throw ApiError(.fileDownload, message: "Nie udało się pobrać pliku (HTTP \(response.status)).", tag: tag)
            }
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("attachments", isDirectory: true)
                .appendingPathComponent("mobidziennik_\(profileId)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var safeName = fileName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
            if safeName.isEmpty { safeName = "zalacznik" }
            let target = dir.appendingPathComponent(safeName)
            try? FileManager.default.removeItem(at: target)
            try response.body.write(to: target)
            return target
        }
    }

    // MARK: - API 2 (`MobidziennikLoginApi2`)

    private static let api2Tag = "MobidziennikLoginApi2"

    var isApi2LoginValid: Bool { loginEmail != nil && loginId != nil && globalId != nil }

    /// Opis urządzenia wysyłany do API 2 (aplikacja mobilna MobiDziennika jest oparta o Cordovę).
    var api2Device: String {
        let device: JSON = [
            "available": true,
            "platform": "iOS",
            "version": "17.0",
            "uuid": .string(deviceId),
            "cordova": "7.1.2",
            "model": "Apple iPhone",
            "manufacturer": "Aplikacja Szkolny.eu",
            "isVirtual": false,
            "serial": "unknown",
            "appVersion": "10.6, 2020.01.09-12.15.53",
            "pushRegistrationId": .null,
        ]
        return device.serializedString()
    }

    func loginApi2() async throws {
        if isApi2LoginValid { return }
        guard serverName != nil, let email = loginEmail, let password else {
            throw ApiError(.loginDataMissing, message: "Brak adresu e-mail konta MobiDziennika (wymagany przez API 2).",
                           tag: Self.api2Tag)
        }
        let response = try await data.http.send(.postForm("https://mobidziennik.pl/logowanie", form: [
            ("api2", "true"),
            ("email", email),
            ("haslo", password),
            ("device", api2Device),
        ], headers: webHeaders))
        let json = try response.json()
        try Self.checkApi2Error(json, response: response, tag: Self.api2Tag)
        if let e = json.getString("email")?.notBlankOrNil { loginEmail = e }
        globalId = json.getString("id_global")
        loginId = json.getString("login")
    }

    static func checkApi2Error(_ json: JSON, response: HTTPResponse?, tag: String) throws {
        guard let error = json.getJsonObject("error") else { return }
        let text = error.getString("type") ?? error.getString("message")
        if text == "LOGIN_ERROR" {
            throw ApiError(.mobidziennikApi2InvalidLogin, message: "MobiDziennik (API 2): nieprawidłowy login lub hasło.",
                           response: response?.text, tag: tag)
        }
        throw ApiError(.mobidziennikApi2Other, message: "MobiDziennik (API 2): \(text ?? "nieznany błąd")",
                       response: response?.text, tag: tag)
    }

    /// `MobidziennikApi2Main` — logowanie urządzenia w API 2 (konfiguracja powiadomień push).
    func syncApi2Main() async throws {
        try await loginApi2()
        var form: [(String, String)] = [
            ("login", loginId ?? ""),
            ("email", loginEmail ?? ""),
            ("haslo", password ?? ""),
            ("device", api2Device),
        ]
        if let authCookie { form.append(("ciasteczko_autoryzacji", authCookie)) }
        let response = try await data.http.send(.postForm("\(baseUrl)/api2/logowanie", form: form, headers: webHeaders))
        let json = try response.json()
        try Self.checkApi2Error(json, response: response, tag: MobidziennikEndpoint.tag(MobidziennikEndpoint.api2Main))
        if let key = json.getJsonObject("user")?.getString("auth_key") { authCookie = key }
        data.setSyncNext(MobidziennikEndpoint.api2Main, syncIn: SYNC_ALWAYS)
    }
}
