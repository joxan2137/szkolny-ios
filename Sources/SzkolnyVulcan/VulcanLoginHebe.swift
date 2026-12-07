//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiednik `login/VulcanLoginHebe.kt`: rejestracja urządzenia w API Hebe tokenem, symbolem i PIN-em
// (strona „Dostęp mobilny” w dzienniku), z wygenerowaniem pary kluczy RSA.
//

import Foundation
import SzkolnyKit

struct VulcanLoginHebe {
    static let tag = "VulcanLoginHebe"

    let hebe: VulcanHebe
    var session: VulcanSession { hebe.session }
    var data: SyncData { hebe.data }

    /// Loguje (rejestruje urządzenie), jeśli to konieczne.
    func login() async throws {
        // „i'm sure this does something useful” — przeniesione bez zmian z Androida
        if data.profile != nil {
            if session.studentSemesterNumber == 1 && session.semester1Id == 0 {
                session.semester1Id = session.studentSemesterNumber
            }
            if session.studentSemesterNumber == 2 && session.semester2Id == 0 {
                session.semester2Id = session.studentSemesterNumber
            }
        }

        session.copyFromLoginStore()

        if data.profile != nil && session.isHebeLoginValid() {
            return
        }
        guard let symbol = session.symbol, !symbol.isEmpty,
              let token = session.apiToken[symbol], !token.isEmpty,
              let pin = session.apiPin[symbol], !pin.isEmpty else {
            throw ApiError(.loginDataMissing, tag: VulcanLoginHebe.tag)
        }
        try await loginWithToken(symbol: symbol, token: token, pin: pin)
    }

    private func loginWithToken(symbol: String, token: String, pin: String) async throws {
        if session.hebePublicKey == nil || session.hebePrivateKey == nil || session.hebePublicHash == nil {
            let keyPair: HebeSigner.KeyPair
            do {
                keyPair = try HebeSigner.generateKeyPair()
            } catch {
                throw ApiError(.unknown, message: "Nie udało się wygenerować klucza: \(error)", tag: VulcanLoginHebe.tag)
            }
            session.hebePublicKey = keyPair.publicPem
            session.hebePrivateKey = keyPair.privatePem
            session.hebePublicHash = keyPair.publicHash
        }

        try await resolveApiUrl(symbol: symbol, token: token)

        let payload: HebeValue = .object([
            ("OS", "Android"),
            ("PIN", .string(pin)),
            ("Certificate", .string(session.hebePublicKey)),
            ("CertificateType", "RSA_PEM"),
            ("DeviceModel", .string(VulcanSession.deviceName)),
            ("SecurityToken", .string(token)),
            ("SelfIdentifier", .string(session.buildDeviceId())),
            ("CertificateThumbprint", .string(session.hebePublicHash)),
        ])
        try await hebe.apiPost(tag: VulcanLoginHebe.tag, endpoint: VulcanApi.registerNew, payload: payload, baseUrl: true,
                               firebaseToken: session.firebaseToken)

        var tokens = session.apiToken
        tokens[symbol] = String(token.prefix(3))
        session.apiToken = tokens
        data.loginStore.removeLoginData("apiPin")
    }

    /// Ustala adres API. Android zna tylko stałą listę prefiksów tokenu (`DataVulcan.apiUrl`);
    /// dla nieznanego prefiksu pobieramy dodatkowo oficjalne reguły routingu Vulcana.
    private func resolveApiUrl(symbol: String, token: String) async throws {
        if session.apiUrl != nil { return }
        let prefix = String(token.prefix(3))
        if let base = try? await fetchRoutingRule(prefix: prefix) {
            data.loginStore.putLoginData("apiUrl", "\(base)/\(symbol)/")
            return
        }
        throw ApiError.vulcan(.loginVulcanInvalidToken,
                              message: "Nieprawidłowy token — nie rozpoznano adresu dziennika (prefiks \(prefix)).",
                              tag: VulcanLoginHebe.tag)
    }

    private func fetchRoutingRule(prefix: String) async throws -> String? {
        guard let url = URL(string: VulcanApi.routingRulesUrl) else { return nil }
        let response = try await hebe.transport(HTTPRequest(url: url, headers: ["User-Agent": VulcanApi.userAgent]))
        guard response.isSuccess else { return nil }
        return VulcanLoginHebe.parseRoutingRules(response.text)[prefix]
    }

    /// `PREFIKS,https://adres` w każdej linii.
    static func parseRoutingRules(_ text: String) -> [String: String] {
        var rules: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty, parts[1].hasPrefix("http") else { continue }
            var url = parts[1]
            while url.hasSuffix("/") { url.removeLast() }
            rules[parts[0]] = url
        }
        return rules
    }
}
