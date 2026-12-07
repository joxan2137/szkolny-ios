//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kacper Ziubryniewicz i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Dane logowania i dane ucznia Platformy Edukacyjnej Podlasie — odpowiednik `DataPodlasie`.
//

import Foundation
import SzkolnyKit

extension SyncData {
    // MARK: Dane logowania (`loginStore`)

    /// Token aplikacji mobilnej.
    var podlasieApiToken: String? {
        loginStore.getLoginData("apiToken")?.trimmingCharacters(in: .whitespacesAndNewlines).notEmptyOrNil
    }

    var podlasieIsApiLoginValid: Bool { podlasieApiToken != nil }

    /// Identyfikator urządzenia (`mobileId`) — na Androidzie `ANDROID_ID`; tutaj losowany raz
    /// i zapamiętywany w danych logowania (serwer liczy urządzenia przypisane do tokenu).
    var podlasieDeviceId: String {
        if let id = loginStore.getLoginData("deviceId")?.notEmptyOrNil { return id }
        let id = (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        loginStore.putLoginData("deviceId", id)
        return id
    }

    // MARK: Dane ucznia (`profile.studentData`)

    var podlasieStudentId: String? { profile?.getStudentData("studentId") }
    var podlasieStudentLogin: String? { profile?.getStudentData("studentLogin") }
    var podlasieClassName: String? { profile?.getStudentData("className") }
    var podlasieCurrentSemester: Int { profile?.getStudentData("currentSemester", default: 0) ?? 0 }

    /// Część domeny loginu ucznia (bez `.podlaskie.pl`), np. `sp1bialystok`.
    var podlasieSchoolShortName: String? { PodlasieData.schoolShortName(login: podlasieStudentLogin) }
    /// Część loginu przed `@`.
    var podlasieLoginShort: String? { PodlasieData.loginShort(login: podlasieStudentLogin) }
}

enum PodlasieData {
    static func schoolShortName(login: String?) -> String? {
        guard let parts = login?.split(separator: "@", omittingEmptySubsequences: false), parts.count > 1 else { return nil }
        return String(parts[1]).replacingOccurrences(of: ".podlaskie.pl", with: "")
    }

    static func loginShort(login: String?) -> String? {
        login?.split(separator: "@", omittingEmptySubsequences: false).first.map(String.init)
    }

    /// `"$schoolShortName:$loginShort:${studentId.crc32()}"` (jak `generateUserCode()` na Androidzie).
    static func userCode(login: String?, studentId: String?) -> String {
        let crc = studentId.map { String($0.crc32) } ?? "null"
        return "\(schoolShortName(login: login) ?? "null"):\(loginShort(login: login) ?? "null"):\(crc)"
    }

    /// „Jan Kowalski” → „Jan K.”
    static func shortName(_ name: String) -> String {
        let parts = name.split(separator: " ", omittingEmptySubsequences: false)
        if parts.count > 1, let c = parts[1].first { return "\(parts[0]) \(c)." }
        return parts.first.map(String.init) ?? ""
    }

    /// Godzina z `yyyy-MM-dd HH:mm:ss` (jak `Time.fromY_m_d_H_m_s`).
    static func timeFromDateTime(_ s: String?) -> STime? {
        guard let s, s.count >= 16 else { return nil }
        let timePart = String(s.dropFirst(11))
        return STime.fromHms(timePart)
    }

    /// Interpretuje wartość pola „Wyloguj z pozostałych urządzeń” (przełącznik lub tekst).
    static func isTrue(_ value: JSON?) -> Bool {
        guard let value else { return false }
        if case .string(let s) = value {
            return ["tak", "t", "true", "1", "yes", "y"].contains(s.trimmingCharacters(in: .whitespaces).lowercased())
        }
        return value.boolValue ?? false
    }
}
