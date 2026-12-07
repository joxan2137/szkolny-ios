//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Dane logowania i dane studenta USOS — odpowiednik `DataUsos` z aplikacji na Androida.
//

import Foundation
import SzkolnyKit

extension SyncData {
    // MARK: Dane logowania (`loginStore`)

    /// Adres serwera USOS API zakończony `/` (np. `https://usosapps.uw.edu.pl/`).
    var usosInstanceUrl: String? { loginStore.getLoginData("instanceUrl")?.notBlankOrNil }
    /// Identyfikator uczelni (na Androidzie z listy uczelni serwera Szkolny.eu; tutaj z adresu serwera).
    var usosSchoolId: String? { loginStore.getLoginData("schoolId")?.notBlankOrNil }
    var usosConsumerKey: String? { loginStore.getLoginData("oauthConsumerKey")?.notBlankOrNil }
    var usosConsumerSecret: String? { loginStore.getLoginData("oauthConsumerSecret")?.notBlankOrNil }

    var usosTokenKey: String? {
        get { loginStore.getLoginData("oauthTokenKey") }
        set {
            if let newValue { loginStore.putLoginData("oauthTokenKey", newValue) } else { loginStore.removeLoginData("oauthTokenKey") }
        }
    }

    var usosTokenSecret: String? {
        get { loginStore.getLoginData("oauthTokenSecret") }
        set {
            if let newValue { loginStore.putLoginData("oauthTokenSecret", newValue) } else { loginStore.removeLoginData("oauthTokenSecret") }
        }
    }

    /// Czy token jest tokenem dostępu użytkownika (a nie tymczasowym tokenem żądania).
    var usosTokenIsUser: Bool {
        get { loginStore.getLoginData("oauthTokenIsUser", default: false) }
        set { loginStore.putLoginData("oauthTokenIsUser", newValue) }
    }

    var usosIsApiLoginValid: Bool { usosTokenKey != nil && usosTokenSecret != nil && usosTokenIsUser }

    // MARK: Dane studenta (`profile.studentData`)

    var usosStudentId: Int {
        get { profile?.getStudentData("studentId", default: 0) ?? 0 }
        set { profile?.putStudentData("studentId", newValue) }
    }

    /// Nazwy cykli dydaktycznych: `id → "orderKey$nazwa"`. Zapisywane jako obiekt JSON
    /// (Android zapisuje ten sam słownik jako tekst JSON — oba formaty są odczytywane).
    var usosTermNames: [String: String] {
        get {
            guard let value = profile?.studentData["termNames"] else { return [:] }
            var object = value.objectValue
            if object == nil, let text = value.stringValue, let parsed = try? JSON.parse(text) {
                object = parsed.objectValue
            }
            return (object ?? [:]).compactMapValues { $0.stringValue }
        }
        set {
            profile?.putStudentData("termNames", JSON.object(newValue.mapValues { JSON.string($0) }))
        }
    }

    /// `"$schoolId:$studentNumber"` (jak `generateUserCode()` na Androidzie).
    var usosUserCode: String {
        "\(usosSchoolId ?? "null"):\(profile?.studentNumber ?? usosStudentId)"
    }
}

enum UsosData {
    /// „Jan Kowalski” → „Jan K.”
    static func shortName(_ name: String) -> String {
        let parts = name.split(separator: " ", omittingEmptySubsequences: false)
        if parts.count > 1, let c = parts[1].first { return "\(parts[0]) \(c)." }
        return parts.first.map(String.init) ?? ""
    }

    /// Numer albumu — tylko cyfry.
    static func studentNumber(_ s: String?) -> Int? {
        guard let s else { return nil }
        return Int(s.filter { $0.isASCII && $0.isNumber })
    }

    /// Tekst w wybranym języku z `LangDict` USOS (`{"pl": …, "en": …}`).
    static func langString(_ json: JSON, _ key: String) -> String? {
        guard let dict = json.getJsonObject(key) else { return nil }
        return dict.getString("pl")?.notEmptyOrNil ?? dict.getString("en")
    }

    /// Godzina z `yyyy-MM-dd HH:mm:ss`.
    static func timeFromDateTime(_ s: String?) -> STime? {
        guard let s, s.count >= 16 else { return nil }
        return STime.fromHms(String(s.dropFirst(11)))
    }

    /// Normalizuje adres serwera USOS API: dodaje `https://`, usuwa ścieżkę `services/…` / `developers/…`,
    /// zapytanie i fragment, dodaje końcowy `/`.
    static func normalizeInstanceUrl(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://" + s
        }
        guard var comps = URLComponents(string: s), let host = comps.host, !host.isEmpty, host.contains(".") else { return nil }
        comps.query = nil
        comps.fragment = nil
        var path = comps.path
        for marker in ["/services", "/developers"] {
            if let r = path.range(of: marker) { path = String(path[..<r.lowerBound]) }
        }
        if !path.hasSuffix("/") { path += "/" }
        comps.path = path
        comps.scheme = comps.scheme?.lowercased()
        comps.host = host.lowercased()
        return comps.string
    }

    /// Identyfikator uczelni z adresu serwera: `https://usosapps.uw.edu.pl/` → `uw.edu.pl`.
    static func schoolId(fromInstanceUrl url: String) -> String? {
        guard let host = URLComponents(string: url)?.host?.lowercased() else { return nil }
        return host.replacingRegex("^(usosapps|usosweb|usos-api|usosapi|usos|apps|api)\\.", with: "")
    }
}
