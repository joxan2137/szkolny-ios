//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kacper Ziubryniewicz i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Klient API Platformy Edukacyjnej Podlasie — odpowiednik `PodlasieApi` z aplikacji na Androida.
//

import Foundation
import SzkolnyKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Warstwa transportowa (podmieniana w testach).
typealias PodlasieTransport = (HTTPRequest) async throws -> HTTPResponse

// MARK: - Kody błędów

public extension ErrorCode {
    /// Przekroczono limit urządzeń (5) przypisanych do tokenu.
    static let podlasieApiDeviceLimit: ErrorCode = "LOGIN_PODLASIE_API_DEVICE_LIMIT"
    static let podlasieApiNoToken: ErrorCode = "PODLASIE_API_NO_TOKEN"
    static let podlasieApiOther: ErrorCode = "PODLASIE_API_OTHER"
    static let podlasieApiDataMissing: ErrorCode = "PODLASIE_API_DATA_MISSING"
}

// MARK: - Stałe

enum PodlasieConst {
    static let apiVersion = "1.0.62"
    static let apiURL = "https://cpdklaser.zeto.bialystok.pl/api"
    static let userEndpoint = "/pobierzDaneUcznia"
    static let logoutDevicesEndpoint = "/wyczyscUrzadzenia"
    /// Aplikacja na Androida wysyła systemowy User-Agent (z tą samą wartością awaryjną).
    static let userAgent = "Dalvik/2.1.0 Android"

    /// Jedyny endpoint: pełny zrzut danych ucznia (`FeatureType.alwaysNeeded`).
    static let endpointMain = 1001
}

// MARK: - Klient

struct PodlasieApi {
    let data: SyncData
    let transport: PodlasieTransport?

    static let securitySalt = "-EYlwYu8u16miVd8tT?oO7cvoUVQrQN0vr!"

    /// Bieżąca godzina w formacie `yyyy-MM-dd HH` (czas polski) — składnik tokenu bezpieczeństwa.
    static func hourString(_ date: Foundation.Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = schoolTimeZone
        f.dateFormat = "yyyy-MM-dd HH"
        return f.string(from: date)
    }

    /// `sha256(sha256(sól + godzina) + sha256(token))` (szesnastkowo, małymi literami).
    static func securityToken(apiToken: String, hour: String) -> String {
        let d1 = (securitySalt + hour).sha256Hex
        let d2 = apiToken.sha256Hex
        return (d1 + d2).sha256Hex
    }

    /// Mapuje `system_message.code` z odpowiedzi na błąd.
    static func checkSystemMessage(_ json: JSON, response: String?, tag: String) throws {
        guard let message = json.getJsonObject("system_message"), let code = message.getInt("code") else { return }
        let serverText = message.getString("message")?.notBlankOrNil
        switch code {
        case 200:
            return
        case 0:
            throw ApiError(.podlasieApiDataMissing, message: "Brak danych w odpowiedzi Platformy Edukacyjnej Podlasie.",
                           response: response, tag: tag)
        case 4:
            throw ApiError(.podlasieApiDeviceLimit,
                           message: "Przekroczono maksymalną liczbę urządzeń (5). Zaloguj się ponownie, wpisując „tak” w polu „Wyloguj z pozostałych urządzeń”.",
                           response: response, tag: tag)
        case 5:
            throw ApiError(.loginInvalidCredentials, message: "Nieprawidłowy token.", response: response, tag: tag)
        default:
            throw ApiError(.podlasieApiOther,
                           message: serverText.map { "Platforma Edukacyjna Podlasie: \($0)" }
                               ?? "Błąd Platformy Edukacyjnej Podlasie (kod \(code)).",
                           response: response, tag: tag)
        }
    }

    func buildRequest(_ endpoint: String, tag: String, now: Foundation.Date = Foundation.Date()) throws -> HTTPRequest {
        guard let token = data.podlasieApiToken else {
            throw ApiError(.podlasieApiNoToken, message: "Brak tokenu aplikacji mobilnej.", tag: tag)
        }
        return try HTTPRequest.get(PodlasieConst.apiURL + endpoint, query: [
            ("token", token),
            ("securityToken", PodlasieApi.securityToken(apiToken: token, hour: PodlasieApi.hourString(now))),
            ("mobileId", data.podlasieDeviceId),
            ("ver", PodlasieConst.apiVersion),
        ], headers: ["User-Agent": PodlasieConst.userAgent])
    }

    /// Wykonuje żądanie GET i zwraca obiekt JSON odpowiedzi (po sprawdzeniu `system_message`).
    func apiGet(_ endpoint: String, tag: String) async throws -> JSON {
        let request = try buildRequest(endpoint, tag: tag)
        let response: HTTPResponse
        if let transport {
            response = try await transport(request)
        } else {
            response = try await data.http.send(request)
        }
        guard response.isSuccess else { throw ApiError.fromHTTP(response, tag: tag) }
        guard !response.body.isEmpty, let json = try? JSON.parse(response.body), json.isObject else {
            throw ApiError(.invalidResponse, message: "Pusta lub nieprawidłowa odpowiedź Platformy Edukacyjnej Podlasie.",
                           response: response.text, tag: tag)
        }
        try PodlasieApi.checkSystemMessage(json, response: response.text, tag: tag)
        return json
    }
}
