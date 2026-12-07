//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Logowanie OAuth 1.0a do USOS API — odpowiednik `UsosLoginApi` z aplikacji na Androida.
//
// 1. `oauth/request_token` → tymczasowy token żądania (zapisywany w danych logowania),
// 2. błąd `loginUserActionRequired` z adresem `oauth/authorize` — aplikacja otwiera przeglądarkę,
// 3. po przekierowaniu na `szkolny://usos-oauth?oauth_token=…&oauth_verifier=…` aplikacja ponawia operację
//    z adresem przekierowania pod kluczem `oauthCallbackUrl` → `oauth/access_token` → token dostępu.
//

import Foundation
import SzkolnyKit

enum UsosLogin {
    static let tag = "UsosLoginApi"
    /// Klucze, pod którymi może przyjść adres przekierowania (`oauthLoginResponse` — nazwa z Androida).
    static let callbackKeys = ["oauthCallbackUrl", "oauthLoginResponse"]

    // MARK: Dane z formularza

    /// Sprawdza i normalizuje dane z formularza logowania (adres serwera, klucz i sekret aplikacji).
    static func prepareLoginData(_ data: SyncData) throws {
        guard let raw = data.loginStore.getLoginData("instanceUrl"),
              let url = UsosData.normalizeInstanceUrl(raw) else {
            throw ApiError(.loginDataMissing,
                           message: "Podaj prawidłowy adres serwera USOS API, np. https://usosapps.uw.edu.pl/",
                           tag: tag)
        }
        if data.loginStore.getLoginData("instanceUrl") != url {
            data.loginStore.putLoginData("instanceUrl", url)
        }
        if data.usosSchoolId == nil, let schoolId = UsosData.schoolId(fromInstanceUrl: url) {
            data.loginStore.putLoginData("schoolId", schoolId)
        }
        for key in ["oauthConsumerKey", "oauthConsumerSecret"] {
            guard let value = data.loginStore.getLoginData(key)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else {
                throw ApiError(.loginDataMissing,
                               message: "Podaj klucz i sekret aplikacji USOS API (Consumer Key / Consumer Secret). Wygenerujesz je na stronie \(url)developers/",
                               tag: tag)
            }
            if data.loginStore.getLoginData(key) != value {
                data.loginStore.putLoginData(key, value)
            }
        }
    }

    // MARK: Przebieg logowania

    /// Zapewnia ważny token dostępu (odpowiednik `UsosLoginApi`).
    static func login(_ data: SyncData, api: UsosApi) async throws {
        for key in callbackKeys {
            if let url = data.arguments?.getString(key)?.notBlankOrNil {
                data.loginStore.putLoginData("oauthCallbackUrl", url)
            }
        }
        if data.usosIsApiLoginValid {
            removeCallback(data)
            return
        }
        if let callbackUrl = callbackUrl(data) {
            try await exchangeToken(data, api: api, callbackUrl: callbackUrl)
            return
        }
        try await authorize(data, api: api)
    }

    static func callbackUrl(_ data: SyncData) -> String? {
        for key in callbackKeys {
            if let url = data.loginStore.getLoginData(key)?.notBlankOrNil { return url }
        }
        return nil
    }

    static func removeCallback(_ data: SyncData) {
        for key in callbackKeys { data.loginStore.removeLoginData(key) }
    }

    /// Pobiera token żądania i zgłasza konieczność autoryzacji w przeglądarce.
    static func authorize(_ data: SyncData, api: UsosApi) async throws -> Never {
        data.usosTokenKey = nil
        data.usosTokenSecret = nil
        data.usosTokenIsUser = false
        removeCallback(data)

        let text = try await api.requestPlain("oauth/request_token", params: [
            ("oauth_callback", UsosConst.oauthCallbackURL),
            ("scopes", UsosConst.scopes.joined(separator: "|")),
        ], tag: tag)
        let response = Dictionary(OAuth1Signer.parseQuery(text), uniquingKeysWith: { first, _ in first })
        guard let token = response["oauth_token"]?.notEmptyOrNil,
              let secret = response["oauth_token_secret"]?.notEmptyOrNil else {
            throw ApiError(.usosOauthIncompleteResponse, message: "Błąd logowania: niekompletna odpowiedź serwera USOS.",
                           response: text, tag: tag)
        }
        data.usosTokenKey = token
        data.usosTokenSecret = secret
        data.usosTokenIsUser = false

        throw ApiError(.loginUserActionRequired,
                       message: "Zaloguj się do USOS w przeglądarce i zezwól aplikacji na dostęp do danych.",
                       tag: tag,
                       userAction: .oauth(url: authorizeURL(data, token: token),
                                          callbackScheme: UsosConst.oauthCallbackScheme,
                                          loginData: data.loginStore.data))
    }

    static func authorizeURL(_ data: SyncData, token: String) -> String {
        let query = OAuth1Signer.formEncode([("interactivity", "confirm_user"), ("oauth_token", token)])
        return "\(data.usosInstanceUrl ?? "")services/oauth/authorize?\(query)"
    }

    /// Parametry z adresu przekierowania (`…?oauth_token=…&oauth_verifier=…`).
    static func parseCallback(_ url: String) -> [String: String] {
        guard url.contains("?") else { return [:] }
        let query = url.substringAfter("?").substringBefore("#")
        return Dictionary(OAuth1Signer.parseQuery(query), uniquingKeysWith: { first, _ in first })
    }

    /// Wymienia token żądania + weryfikator na token dostępu.
    static func exchangeToken(_ data: SyncData, api: UsosApi, callbackUrl: String) async throws {
        // Adres przekierowania jest jednorazowy — w razie błędu kolejna próba rozpocznie autoryzację od nowa.
        removeCallback(data)
        let response = parseCallback(callbackUrl)
        guard let requestToken = data.usosTokenKey, response["oauth_token"] == requestToken else {
            throw ApiError(.usosOauthGotDifferentToken, message: "Błąd logowania: otrzymano nieprawidłowy token. Zaloguj się ponownie.",
                           response: callbackUrl, tag: tag)
        }
        guard let verifier = response["oauth_verifier"]?.notBlankOrNil else {
            throw ApiError(.usosOauthIncompleteResponse,
                           message: "Logowanie nie zostało dokończone (brak kodu weryfikacyjnego). Zaloguj się ponownie.",
                           response: callbackUrl, tag: tag)
        }

        let text = try await api.requestPlain("oauth/access_token", params: [("oauth_verifier", verifier)], tag: tag)
        let access = Dictionary(OAuth1Signer.parseQuery(text), uniquingKeysWith: { first, _ in first })
        data.usosTokenKey = access["oauth_token"]?.notEmptyOrNil
        data.usosTokenSecret = access["oauth_token_secret"]?.notEmptyOrNil
        data.usosTokenIsUser = data.usosTokenKey != nil && data.usosTokenSecret != nil
        guard data.usosTokenIsUser else {
            throw ApiError(.usosOauthIncompleteResponse, message: "Błąd logowania: niekompletna odpowiedź serwera USOS.",
                           response: text, tag: tag)
        }
    }
}
