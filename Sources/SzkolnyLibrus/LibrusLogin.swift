//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Logowanie: `LibrusLogin`, `LibrusLoginPortal`, `LibrusLoginApi`, `SynergiaTokenExtractor`,
// `LibrusLoginSynergia`, `LibrusLoginMessages`.
//

import Foundation
import SzkolnyKit

// MARK: - Parsowanie strony logowania Portalu (czyste funkcje)

enum LibrusPortalPage {
    enum Location: Equatable {
        case code(String)
        case rejectedClient
        case redirect(String)
    }

    struct LoginForm: Equatable {
        var csrfToken: String
        var action: String?
        var hiddenInputs: [String: String]
    }

    static func parseLocation(_ location: String) -> Location {
        if let m = location.firstMatch("app://librus\\?code=([^&?]+)") { return .code(m[1]) }
        if location.contains("rejected_client") { return .rejectedClient }
        return .redirect(location)
    }

    /// Kod autoryzacji z adresu przekierowania (`app://librus?code=…`).
    static func code(fromCallback url: String) -> String? {
        if case .code(let c) = parseLocation(url) { return c.urlDecoded }
        return URLComponents(string: url)?.queryItems?.first { $0.name == "code" }?.value
    }

    static func parseLoginForm(_ html: String) -> LoginForm {
        let csrf = html.firstMatch("name=\"csrf-token\" content=\"([A-z0-9=+/\\-_]+?)\"")?[1] ?? ""
        var action: String?
        for m in html.allMatches("<form .*?action=\"(.+?)\"") {
            let form = m[0].lowercased()
            if form.contains("login") && form.contains("post") { action = m[1] }
        }
        var hidden: [String: String] = [:]
        for m in html.allMatches("<input .*?type=\"hidden\".+?>") {
            let input = m[0]
            guard let name = input.firstMatch("name=\"(.+?)\"")?[1],
                  let value = input.firstMatch("value=\"(.+?)\"")?[1] else { continue }
            hidden[name] = value.htmlDecoded
        }
        return LoginForm(csrfToken: csrf, action: action, hiddenInputs: hidden)
    }

    enum PageError: Equatable {
        case none
        case error(ErrorCode)
        case captcha(siteKey: String?)
    }

    /// `LibrusLoginPortal.checkError`
    static func checkError(_ text: String) -> PageError {
        if text.contains("librus_account_settings_main") { return .none }
        if text.contains("Sesja logowania wygasła") { return .error(.librusPortalCsrfExpired) }
        if text.contains("Upewnij się, że nie") { return .error(.loginInvalidCredentials) }
        if text.contains("Podany adres e-mail jest nieprawidłowy.") { return .error(.loginInvalidCredentials) }
        if text.contains("robotem") || text.contains("g-recaptcha") || text.contains("captchaValidate") {
            return .captcha(siteKey: text.firstMatch("data-sitekey=\"(.+?)\"")?[1])
        }
        return .none
    }
}

// MARK: - Logowanie

extension LibrusContext {
    /// Loguje wszystkie potrzebne metody (wraz z zależnościami) — `LibrusLogin`.
    func login(_ methods: [LibrusLoginMethod]) async throws {
        let all = Set(methods.flatMap { loginChain($0) }).sorted()
        for method in all where isPossible(method) {
            if loginMethods.contains(method) { continue }
            if let failed = failedLogins[method] { throw failed }
            try data.checkCancelled()
            do {
                switch method {
                case .portal: try await loginPortal()
                case .api: try await loginApi()
                case .synergia: try await loginSynergia()
                case .messages: try await loginMessages()
                }
                loginMethods.insert(method)
            } catch let error as ApiError {
                if error.code != .cancelled && error.code != .loginUserActionRequired {
                    failedLogins[method] = error
                }
                throw error
            }
        }
    }

    func login(_ method: LibrusLoginMethod) async throws {
        try await login([method])
    }

    // MARK: Portal (LIBRUS Rodzina)

    func loginPortal() async throws {
        let tag = "LoginLibrusPortal"
        guard mode == .librusEmail else { throw ApiError(.loginMethodNotSatisfied, tag: tag) }

        // dokończenie logowania w przeglądarce (np. po CAPTCHA)
        if let callback = data.loginStore.getLoginData("oauthCallbackUrl") {
            data.loginStore.removeLoginData("oauthCallbackUrl")
            guard let code = LibrusPortalPage.code(fromCallback: callback) else {
                throw LibrusErrors.error(.librusPortalNoCode, tag: tag, response: callback,
                                         message: "Logowanie w przeglądarce nie zostało dokończone.")
            }
            try await portalAccessToken(code: code, refreshToken: nil)
            return
        }

        if isPortalLoginValid() { return }
        data.http.cookies.clear(domain: LibrusConst.portalHost)
        if let refreshToken = portalRefreshToken, !refreshToken.isEmpty {
            try await portalAccessToken(code: nil, refreshToken: refreshToken)
            return
        }
        guard portalEmail != nil, portalPassword != nil else { throw ApiError(.loginDataMissing, tag: tag) }
        try await portalAuthorize()
    }

    /// Przejście przez formularz logowania Portalu aż do przekierowania `app://librus?code=…`.
    private func portalAuthorize() async throws {
        let tag = "LoginLibrusPortal"
        var url = LibrusConst.authorizeURL
        var referer: String?
        var loginPerformed = false

        for _ in 0..<25 {
            try data.checkCancelled()
            var headers = ["User-Agent": LibrusConst.userAgent, "X-Requested-With": LibrusConst.requestedWithHeader]
            if let referer { headers["Referer"] = referer }
            let response = try await data.http.send(.get(url, headers: headers, followRedirects: false))
            let text = response.text

            if let location = response.location {
                switch LibrusPortalPage.parseLocation(LibrusUtil.resolve(location, relativeTo: response.url)) {
                case .code(let code):
                    try await portalAccessToken(code: code, refreshToken: nil)
                    return
                case .rejectedClient:
                    throw LibrusErrors.error(.librusPortalInvalidClientId, tag: tag, response: "Location: \(location)\n\(text)",
                                             message: "Portal Librus odrzucił klienta aplikacji.")
                case .redirect(let next):
                    url = next
                    referer = nil
                    continue
                }
            }

            if let error = portalPageError(text, tag: tag) { throw error }

            // formularz logowania
            if loginPerformed { throw LibrusErrors.error(.librusPortalActionError, tag: tag, response: text) }
            let form = LibrusPortalPage.parseLoginForm(text)
            var params: [(String, String)] = [("email", portalEmail ?? ""), ("password", portalPassword ?? "")]
            for (k, v) in form.hiddenInputs.sorted(by: { $0.key < $1.key }) where k != "email" && k != "password" {
                params.append((k, v))
            }
            let loginResponse = try await data.http.send(.postForm(
                LibrusConst.loginURL, form: params,
                headers: ["User-Agent": LibrusConst.userAgent, "X-Requested-With": LibrusConst.requestedWithHeader,
                          "Referer": url, "X-CSRF-TOKEN": form.csrfToken],
                followRedirects: false))
            loginPerformed = true
            let loginLocation = loginResponse.location
            if loginLocation == "\(LibrusConst.redirectURL)?command=close" {
                throw ApiError(.maintenance, message: "Portal Librus jest w trakcie prac technicznych.",
                               response: loginResponse.text, tag: tag)
            }
            referer = url
            url = loginLocation.map { LibrusUtil.resolve($0, relativeTo: loginResponse.url) } ?? LibrusConst.authorizeURL
        }
        throw LibrusErrors.error(.librusPortalActionError, tag: tag, message: "Zbyt wiele przekierowań podczas logowania.")
    }

    /// Błąd strony logowania Portalu (`LibrusLoginPortal.checkError`); CAPTCHA → logowanie w przeglądarce.
    func portalPageError(_ text: String, tag: String) -> ApiError? {
        switch LibrusPortalPage.checkError(text) {
        case .none:
            return nil
        case .error(let code):
            return LibrusErrors.error(code, tag: tag, response: text)
        case .captcha(let siteKey):
            guard siteKey != nil else { return LibrusErrors.error(.librusPortalActionError, tag: tag, response: text) }
            return ApiError(.loginUserActionRequired,
                            message: "Logowanie do LIBRUS Rodzina wymaga rozwiązania zadania CAPTCHA. Zaloguj się w przeglądarce, aby kontynuować.",
                            tag: tag,
                            userAction: .oauth(url: LibrusConst.authorizeURL, callbackScheme: LibrusConst.callbackScheme,
                                               loginData: data.loginStore.data))
        }
    }

    /// Wymiana kodu autoryzacji lub tokenu odświeżania na token dostępu Portalu.
    private func portalAccessToken(code: String?, refreshToken: String?) async throws {
        let tag = "LoginLibrusPortal"
        var form: [(String, String)] = [("client_id", LibrusConst.clientId)]
        if let code {
            form += [("grant_type", "authorization_code"), ("code", code), ("redirect_uri", LibrusConst.redirectURL)]
        } else if let refreshToken {
            form += [("grant_type", "refresh_token"), ("refresh_token", refreshToken)]
        }
        let response = try await data.http.send(.postForm(LibrusConst.tokenURL, form: form,
                                                          headers: ["User-Agent": LibrusConst.userAgent]))
        try applyPortalToken(response, tag: tag)
    }

    func applyPortalToken(_ response: HTTPResponse, tag: String) throws {
        guard let json = try? JSON.parse(response.body) else {
            if response.status >= 500 { throw ApiError.fromHTTP(response, tag: tag) }
            throw ApiError(.invalidResponse, response: response.text, tag: tag)
        }
        if response.status != 200 {
            if let error = json.getString("hint") ?? json.getString("error") {
                let code = LibrusResponse.portalTokenErrorCode(error)
                throw LibrusErrors.error(code, tag: tag, response: response.text,
                                         message: code == .librusPortalLoginOther ? "Błąd logowania do Portalu Librus: \(error)" : nil)
            }
            throw ApiError.fromHTTP(response, tag: tag)
        }
        guard let accessToken = json.getString("access_token"), let refreshToken = json.getString("refresh_token") else {
            throw ApiError(.invalidResponse, message: "Brak tokenu w odpowiedzi Portalu Librus.", response: response.text, tag: tag)
        }
        portalAccessToken = accessToken
        portalRefreshToken = refreshToken
        portalTokenExpiryTime = LibrusUtil.unixDate(response) + Int64(json.getInt("expires_in") ?? 86400)
    }

    // MARK: API Synergii

    func loginApi() async throws {
        let tag = "LoginLibrusApi"
        if mode == .librusEmail && profile == nil { throw ApiError(.profileMissing, tag: tag) }
        if isApiLoginValid() { return }

        switch mode {
        case .librusEmail:
            guard loginMethods.contains(.portal) else { throw ApiError(.loginMethodNotSatisfied, tag: tag) }
            try await synergiaTokenExtractor()
        case .librusSynergia:
            if let refresh = apiRefreshToken {
                do {
                    try await apiToken(LibrusConst.apiTokenURL, basicAuth: true, form: [
                        ("grant_type", "refresh_token"), ("refresh_token", refresh),
                        ("librus_long_term_token", "1"), ("librus_rules_accepted", "1"),
                    ], tag: tag)
                } catch let error as ApiError where error.code == .loginInvalidCredentials && apiLogin != nil && apiPassword != nil {
                    // token odświeżania unieważniony — zaloguj ponownie loginem i hasłem
                    clearApiRefreshToken()
                    try await synergiaGetToken(tag: tag)
                }
            } else if apiLogin != nil && apiPassword != nil {
                try await synergiaGetToken(tag: tag)
            } else {
                throw ApiError(.loginDataMissing, tag: tag)
            }
        case .librusJst:
            if let refresh = apiRefreshToken {
                try await apiToken(LibrusConst.apiTokenJstURL, basicAuth: false, form: [
                    ("grant_type", "refresh_token"), ("client_id", LibrusConst.apiClientIdJst), ("refresh_token", refresh),
                    ("librus_long_term_token", "1"), ("mobile_app_accept_rules", "1"), ("synergy_accept_rules", "1"),
                ], tag: tag)
            } else if let code = apiCode, let pin = apiPin {
                try await apiToken(LibrusConst.apiTokenJstURL, basicAuth: false, form: [
                    ("grant_type", "implicit_grant"), ("client_id", LibrusConst.apiClientIdJst),
                    ("secret", LibrusConst.apiSecretJst), ("code", code), ("pin", pin),
                    ("librus_rules_accepted", "1"), ("librus_mobile_rules_accepted", "1"), ("librus_long_term_token", "1"),
                ], tag: tag)
            } else {
                throw ApiError(.loginDataMissing, tag: tag)
            }
        default:
            throw ApiError(.loginMethodNotSatisfied, tag: tag)
        }
    }

    private func synergiaGetToken(tag: String) async throws {
        try await apiToken(LibrusConst.apiTokenURL, basicAuth: true, form: [
            ("grant_type", "password"), ("username", apiLogin ?? ""), ("password", apiPassword ?? ""),
            ("librus_long_term_token", "1"), ("librus_rules_accepted", "1"),
        ], tag: tag)
    }

    private func apiToken(_ url: String, basicAuth: Bool, form: [(String, String)], tag: String) async throws {
        var headers = ["User-Agent": LibrusConst.userAgent]
        if basicAuth { headers["Authorization"] = "Basic \(LibrusConst.apiAuthorization)" }
        let response = try await data.http.send(.postForm(url, form: form, headers: headers))
        try applyApiToken(response, tag: tag)
    }

    func applyApiToken(_ response: HTTPResponse, tag: String) throws {
        if response.status == 503 {
            throw ApiError(.maintenance, message: "API Librusa jest w trakcie prac technicznych.", response: response.text, tag: tag)
        }
        guard let json = try? JSON.parse(response.body) else {
            if response.status >= 500 { throw ApiError.fromHTTP(response, tag: tag) }
            throw ApiError(.invalidResponse, response: response.text, tag: tag)
        }
        if response.status != 200, let error = json.getString("error") {
            let code = LibrusResponse.apiTokenErrorCode(error)
            throw LibrusErrors.error(code, tag: tag, response: response.text,
                                     message: code == .librusApiLoginOther
                                        ? "Błąd logowania do Librusa: \(json.getString("error_description") ?? error)" : nil)
        }
        guard let accessToken = json.getString("access_token") else {
            throw ApiError(.invalidResponse, message: "Brak tokenu w odpowiedzi API Librusa.", response: response.text, tag: tag)
        }
        apiAccessToken = accessToken
        apiRefreshToken = json.getString("refresh_token")
        apiTokenExpiryTime = LibrusUtil.unixDate(response) + Int64(json.getInt("expires_in") ?? 86400)
    }

    /// Token API dla konta Synergia z konta LIBRUS Rodzina (`SynergiaTokenExtractor`).
    private func synergiaTokenExtractor() async throws {
        let tag = "SynergiaTokenExtractor"
        guard mode == .librusEmail else { throw ApiError(.loginMethodNotSatisfied, tag: tag) }
        guard profile != nil else { throw ApiError(.profileMissing, tag: tag) }
        if apiTokenExpiryTime - 30 > nowUnix, !(apiAccessToken ?? "").isEmpty { return }
        guard let accountLogin = apiLogin, portalAccessToken != nil else { throw ApiError(.loginDataMissing, tag: tag) }
        let (json, response) = try await portalGet(LibrusConst.accountURL + accountLogin.urlEncoded, tag: tag)
        guard json.getInt("id") != nil, let token = json.getString("accessToken") else {
            throw LibrusErrors.error(.librusPortalSynergiaTokenMissing, tag: tag, response: response.text)
        }
        apiAccessToken = token
        apiTokenExpiryTime = LibrusUtil.unixDate(response) + 6 * LibrusConst.hour
    }

    // MARK: Synergia (strona WWW)

    func loginSynergia() async throws {
        let tag = "LoginLibrusSynergia"
        guard profile != nil else { throw ApiError(.profileMissing, tag: tag) }
        if isSynergiaLoginValid(), let sid = synergiaSessionId {
            data.http.cookies.set(name: "DZIENNIKSID", value: sid, domain: LibrusConst.synergiaHost)
            return
        }
        data.http.cookies.clear(domain: LibrusConst.synergiaHost)
        guard loginMethods.contains(.api) else { throw ApiError(.loginDataMissing, tag: tag) }

        // AutoLoginToken
        let json = try await apiGet("AutoLoginToken", method: "POST", tag: tag)
        guard let token = json.getString("Token") else {
            throw LibrusErrors.error(.librusSynergiaNoToken, tag: tag, response: json.serializedString())
        }
        data.http.cookies.clear(domain: LibrusConst.synergiaHost)
        let url = LibrusConst.synergiaTokenLoginURL.replacingOccurrences(of: "TOKEN", with: token) + "/uczen/widok/centrum_powiadomien"
        let response = try await data.http.send(.get(url, headers: ["User-Agent": LibrusConst.userAgent], followRedirects: false))
        let location = response.location
        if location?.hasSuffix("przerwa_techniczna") == true {
            throw LibrusErrors.error(.librusSynergiaMaintenance, tag: tag, response: response.text)
        }
        guard location?.hasSuffix("centrum_powiadomien") == true else {
            throw LibrusErrors.error(.librusSynergiaTokenInvalid, tag: tag, response: response.text)
        }
        guard let sid = data.http.cookies.get("DZIENNIKSID", domain: LibrusConst.synergiaHost) else {
            throw LibrusErrors.error(.librusSynergiaNoSessionId, tag: tag, response: response.text)
        }
        synergiaSessionId = sid
        synergiaSessionIdExpiryTime = LibrusUtil.unixDate(response) + 45 * LibrusConst.minute
    }

    // MARK: Wiadomości

    func loginMessages() async throws {
        let tag = "LoginLibrusMessages"
        guard profile != nil else { throw ApiError(.profileMissing, tag: tag) }
        if isMessagesLoginValid(), let sid = messagesSessionId {
            data.http.cookies.set(name: "DZIENNIKSID", value: sid, domain: LibrusConst.messagesHost)
            return
        }
        data.http.cookies.clear(domain: LibrusConst.messagesHost)
        guard loginMethods.contains(.synergia) else { throw ApiError(.loginDataMissing, tag: tag) }
        if let sid = synergiaSessionId {
            data.http.cookies.set(name: "DZIENNIKSID", value: sid, domain: LibrusConst.synergiaHost)
        }

        var url = LibrusConst.synergiaMessagesLoginURL
        for _ in 0..<10 {
            try data.checkCancelled()
            let response = try await data.http.send(.get(url, headers: ["User-Agent": LibrusConst.synergiaUserAgent],
                                                         followRedirects: false))
            let location = response.location.map { LibrusUtil.resolve($0, relativeTo: response.url) }
            let text = response.text
            switch LibrusMessagesLogin.evaluate(location: location, text: text) {
            case .follow(let next):
                url = next
                continue
            case .success:
                try saveMessagesSessionId(response, tag: tag)
                return
            case .unavailable:
                // CAPTCHA (na Androidzie rozwiązywana w ukrytym WebView) — wiadomości pobierane ze Synergii
                messagesLoginSuccessful = false
                return
            case .error(let code):
                throw LibrusErrors.error(code, tag: tag, response: text,
                                         message: code == .librusMessagesOther ? "Nie udało się zalogować do modułu wiadomości." : nil)
            }
        }
        throw LibrusErrors.error(.librusMessagesOther, tag: tag, message: "Zbyt wiele przekierowań podczas logowania do wiadomości.")
    }

    private func saveMessagesSessionId(_ response: HTTPResponse, tag: String) throws {
        guard var sid = data.http.cookies.get("DZIENNIKSID", domain: LibrusConst.messagesHost) else {
            throw LibrusErrors.error(.librusMessagesNoSessionId, tag: tag, response: response.text)
        }
        sid = sid.replacingOccurrences(of: "-MAINT", with: "").replacingOccurrences(of: "MAINT", with: "")
        messagesSessionId = sid
        messagesSessionIdExpiryTime = LibrusUtil.unixDate(response) + 45 * LibrusConst.minute
        data.http.cookies.set(name: "DZIENNIKSID", value: sid, domain: LibrusConst.messagesHost)
    }
}

enum LibrusMessagesLogin {
    enum Result: Equatable {
        case follow(String)
        case success
        case unavailable
        case error(ErrorCode)
    }

    /// Ocena odpowiedzi podczas logowania do modułu wiadomości (`LibrusLoginMessages.callback`).
    static func evaluate(location: String?, text: String) -> Result {
        if let location, location.contains("MultiDomainLogon") { return .follow(location) }
        if let location, location.contains("AutoLogon") { return .success }
        if text.contains("grecaptcha.ready") { return .unavailable }
        if text.contains("<status>ok</status>") { return .success }
        if text.contains("<message>Niepoprawny login i/lub hasło.</message>") { return .error(.loginInvalidCredentials) }
        if text.contains("stop.png") { return .error(.librusSynergiaAccessDenied) }
        if text.contains("eAccessDeny") { return .unavailable }
        if text.contains("OffLine") { return .error(.librusMessagesMaintenance) }
        if text.contains("<status>error</status>") { return .error(.librusMessagesError) }
        if text.contains("<type>eVarWhitThisNameNotExists</type>") { return .error(.librusMessagesAccessDenied) }
        return .error(.librusMessagesOther)
    }
}
