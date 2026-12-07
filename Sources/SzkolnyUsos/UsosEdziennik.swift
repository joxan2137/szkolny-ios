//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// USOS — odpowiednik klas `Usos`, `UsosLogin`, `UsosFirstLogin` i `UsosData` z aplikacji na Androida.
//
// Aplikacja na Androida pobiera listę uczelni (adres serwera USOS API, klucz i sekret aplikacji)
// z serwera Szkolny.eu, niedostępnego w tej wersji — dlatego użytkownik podaje je w formularzu logowania.
//

import Foundation
import SzkolnyKit

public final class UsosEdziennik: Edziennik {
    public init() {}

    /// Podmiana warstwy sieciowej (testy).
    var transport: UsosTransport?

    public static let loginType: LoginType = .usos

    public static let loginModes: [LoginModeInfo] = [
        LoginModeInfo(
            mode: .usosOauth,
            name: "Logowanie z użyciem przeglądarki",
            description: "Podaj adres serwera USOS API swojej uczelni (np. https://usosapps.uw.edu.pl/) oraz klucz "
                + "i sekret aplikacji (Consumer Key i Consumer Secret). Własny klucz wygenerujesz za darmo na stronie "
                + "<adres serwera>/developers/ (np. https://usosapps.uw.edu.pl/developers/), logując się kontem "
                + "uczelnianym. Następnie zalogujesz się do USOS w przeglądarce i zezwolisz aplikacji na dostęp "
                + "do danych (plan zajęć, oceny, przedmioty).",
            fields: [
                LoginField(key: "instanceUrl", title: "Adres serwera USOS API", hint: "https://usosapps.uw.edu.pl/",
                           kind: .url, isRequired: true,
                           validationRegex: "(?i)\\s*(https?://)?[a-z0-9.-]+\\.[a-z]{2,}(:[0-9]+)?(/\\S*)?\\s*"),
                LoginField(key: "oauthConsumerKey", title: "Klucz aplikacji (Consumer Key)", kind: .text, isRequired: true),
                LoginField(key: "oauthConsumerSecret", title: "Sekret aplikacji (Consumer Secret)", kind: .password,
                           isRequired: true),
            ],
            oauthURL: nil,
            oauthCallbackPrefix: UsosConst.oauthCallbackURL
        ),
    ]

    private func api(_ data: SyncData) -> UsosApi { UsosApi(data: data, transport: transport) }

    // MARK: Pierwsze logowanie

    public func firstLogin(_ data: SyncData) async throws {
        try UsosLogin.prepareLoginData(data)
        let api = api(data)
        data.progress(0.2, "Logowanie do USOS…")
        try await UsosLogin.login(data, api: api)

        try data.checkCancelled()
        data.progress(0.6, "Pobieranie danych studenta…")
        let json = try await api.requestJSON("users/user", params: [("fields", UsosFields.firstLoginUser)],
                                             tag: UsosFirstLogin.tag)
        data.firstLoginProfiles = [try UsosFirstLogin.buildProfile(data, json: json)]
        data.progress(1.0)
    }

    // MARK: Synchronizacja

    public func sync(_ data: SyncData, features: Set<FeatureType>) async throws {
        guard data.profile != nil else { throw ApiError(.profileMissing) }
        try UsosLogin.prepareLoginData(data)
        let api = api(data)
        let endpoints = UsosFeatures.endpoints(for: features, data: data)

        data.progress(0.05, "Logowanie do USOS…")
        try await UsosLogin.login(data, api: api)

        for (i, endpointId) in endpoints.enumerated() {
            try data.checkCancelled()
            data.progress(0.1 + 0.9 * Double(i) / Double(endpoints.count), UsosFeatures.progressText(endpointId))
            do {
                try await UsosFeatures.run(endpointId, data: data, api: api)
            } catch let error as ApiError where UsosEdziennik.isCritical(error) {
                throw error
            } catch {
                data.warn(error, tag: UsosFeatures.tag(endpointId))
            }
        }
        data.progress(1.0, "Gotowe")
    }

    /// Błędy przerywające całą synchronizację (pozostałe są ostrzeżeniami pojedynczych endpointów).
    static func isCritical(_ error: ApiError) -> Bool {
        [.cancelled, .noInternet, .loginUserActionRequired, .loginInvalidCredentials, .loginTokenExpired,
         .loginDataMissing].contains(error.code)
    }
}
