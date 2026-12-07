//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kacper Ziubryniewicz i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Platforma Edukacyjna Podlasie — odpowiednik klas `Podlasie`, `PodlasieLogin`, `PodlasieLoginApi`,
// `PodlasieFirstLogin` i `PodlasieData` z aplikacji na Androida.
//

import Foundation
import SzkolnyKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class PodlasieEdziennik: Edziennik {
    public init() {}

    /// Podmiana warstwy sieciowej (testy).
    var transport: PodlasieTransport?

    public static let loginType: LoginType = .podlasie

    public static let loginModes: [LoginModeInfo] = [
        LoginModeInfo(
            mode: .podlasieApi,
            name: "Zaloguj używając tokenu",
            description: "Podaj token aplikacji mobilnej Platformy Edukacyjnej Podlasie (10 znaków: litery i cyfry). "
                + "Token może być używany na najwyżej 5 urządzeniach — jeśli ten limit został przekroczony, "
                + "włącz opcję „Wyloguj z pozostałych urządzeń”.",
            fields: [
                LoginField(key: "apiToken", title: "Token", hint: "10 znaków, np. Ab12Cd34Ef", kind: .text,
                           isRequired: true, validationRegex: "[a-zA-Z0-9]{10}"),
                LoginField(key: "logoutDevices", title: "Wyloguj z pozostałych urządzeń",
                           hint: "Usuwa ten token z innych urządzeń, na których jest używany.", kind: .toggle,
                           isRequired: false, defaultValue: "false"),
            ],
            isRecommended: true
        ),
    ]

    private func api(_ data: SyncData) -> PodlasieApi { PodlasieApi(data: data, transport: transport) }

    /// Odpowiednik `PodlasieLoginApi` — wystarczy obecność tokenu.
    private func login(_ data: SyncData) throws {
        if let token = data.podlasieApiToken, data.loginStore.getLoginData("apiToken") != token {
            data.loginStore.putLoginData("apiToken", token)
        }
        guard data.podlasieIsApiLoginValid else {
            throw ApiError(.loginDataMissing, message: "Brak tokenu aplikacji mobilnej.", tag: "PodlasieLoginApi")
        }
    }

    // MARK: Pierwsze logowanie

    public func firstLogin(_ data: SyncData) async throws {
        try login(data)
        let api = api(data)

        if PodlasieData.isTrue(data.loginStore.data["logoutDevices"]) {
            data.progress(0.2, "Wylogowywanie z pozostałych urządzeń…")
            _ = try await api.apiGet(PodlasieConst.logoutDevicesEndpoint, tag: PodlasieFirstLogin.tag)
        }
        // Flaga jednorazowa — nie przechowujemy jej w danych logowania.
        data.loginStore.removeLoginData("logoutDevices")

        try data.checkCancelled()
        data.progress(0.5, "Pobieranie danych ucznia…")
        let json = try await api.apiGet(PodlasieConst.userEndpoint, tag: PodlasieFirstLogin.tag)
        data.firstLoginProfiles = [PodlasieFirstLogin.buildProfile(data, json: json)]
        data.progress(1.0)
    }

    // MARK: Synchronizacja

    public func sync(_ data: SyncData, features: Set<FeatureType>) async throws {
        guard data.profile != nil else { throw ApiError(.profileMissing) }
        data.progress(0.05, "Logowanie do Platformy Edukacyjnej Podlasie…")
        try login(data)

        // Jedyny endpoint należy do `FeatureType.alwaysNeeded` — pobierany przy każdej synchronizacji.
        guard data.shouldSync(PodlasieConst.endpointMain) else {
            data.progress(1.0)
            return
        }
        try data.checkCancelled()
        data.progress(0.2, "Pobieranie danych…")
        let json = try await api(data).apiGet(PodlasieConst.userEndpoint, tag: PodlasieMain.tag)
        try data.checkCancelled()
        data.progress(0.8, "Przetwarzanie danych…")
        PodlasieMain.process(data, json: json)
        data.progress(1.0, "Gotowe")
    }

    // MARK: Załączniki

    /// Nazwa załącznika ma postać „plik.ext:adres” (adres pliku zapisany przy synchronizacji zadań).
    public func getAttachment(_ data: SyncData, owner: AttachmentOwner, attachmentId: Int64, attachmentName: String) async throws {
        let fileName = attachmentName.substringBefore(":")
        let fileUrl = attachmentName.substringAfter(":")
        guard let url = URL(string: fileUrl), url.scheme != nil else {
            throw ApiError(.invalidUrl, message: "Nieprawidłowy adres załącznika.", tag: "PodlasieAttachment")
        }
        let request = HTTPRequest(url: url, headers: ["User-Agent": PodlasieConst.userAgent])
        data.downloadedFile = try await data.http.download(request, fileName: "\(data.profileId)_\(attachmentId)_\(fileName)")
    }
}
