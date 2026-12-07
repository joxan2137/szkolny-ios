//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Pierwsze logowanie (`LibrusFirstLogin`): lista kont Synergii z Portalu lub dane konta z API.
//

import Foundation
import SzkolnyKit

extension LibrusContext {
    /// Profile z listy kont Synergii konta LIBRUS Rodzina (`/v3/SynergiaAccounts`).
    func profilesFromPortalAccounts(_ json: JSON, response: String? = nil) throws -> [Profile] {
        let tag = "LibrusFirstLogin"
        guard let accounts = json.getJsonArray("accounts"), !accounts.isEmpty else { return [] }
        let accountDataTime = json.getLong("lastModification") ?? 0
        var firstProfileId = data.loginStore.id
        var profiles: [Profile] = []
        for account in accounts where account.isObject {
            switch account.getString("state") {
            case "requiring_an_action":
                throw LibrusErrors.error(.librusPortalSynergiaDisconnected, tag: tag, response: response ?? json.serializedString())
            case "need-activation":
                throw LibrusErrors.error(.librusPortalNotActivated, tag: tag, response: response ?? json.serializedString())
            default:
                break
            }
            let isParent = account.getString("group") == "parent"
            guard let id = account.getInt("id"), let login = account.getString("login"),
                  let token = account.getString("accessToken") else { continue }
            let studentNameLong = (account.getString("studentName") ?? "").fixName()
            var profile = Profile(id: firstProfileId, loginStoreId: data.loginStore.id, loginStoreType: .librus,
                                  name: studentNameLong, subname: portalEmail, studentNameLong: studentNameLong,
                                  studentNameShort: LibrusUtil.shortName(studentNameLong),
                                  // brak imienia rodzica w odpowiedzi — tymczasowo imię ucznia (jak w oryginale)
                                  accountName: isParent ? studentNameLong : nil)
            firstProfileId += 1
            profile.studentData.put("accountId", id)
            profile.studentData.put("accountLogin", login)
            profile.studentData.put("accountToken", token)
            profile.studentData.put("accountTokenTime", accountDataTime + LibrusConst.day)
            profiles.append(profile)
        }
        return profiles
    }

    /// Profil na podstawie odpowiedzi `Me` (logowanie loginem Synergii lub kodem JST).
    func profileFromMe(_ json: JSON) -> Profile {
        let me = json.getJsonObject("Me")
        let account = me?.getJsonObject("Account")
        let user = me?.getJsonObject("User")
        let login = account?.getString("Login")
        let isParent = (5...6).contains(account?.getInt("GroupId") ?? 0)
        let studentNameLong = LibrusUtil.fullName(user?.getString("FirstName"), user?.getString("LastName"))
        let accountName = isParent ? LibrusUtil.fullName(account?.getString("FirstName"), account?.getString("LastName")) : nil
        var profile = Profile(id: data.loginStore.id, loginStoreId: data.loginStore.id, loginStoreType: .librus,
                              name: studentNameLong, subname: login, studentNameLong: studentNameLong,
                              studentNameShort: LibrusUtil.shortName(studentNameLong), accountName: accountName)
        // tokeny zapisane podczas logowania (bez hasła — to zostaje w danych logowania)
        var studentData = self.studentData
        studentData.removeValue(forKey: "accountPassword")
        studentData.put("isPremium", account?.getBoolean("IsPremium") == true || account?.getBoolean("IsPremiumDemo") == true)
        studentData.put("accountId", account?.getInt("Id") ?? 0)
        studentData.put("accountLogin", apiLogin ?? login)
        studentData.put("accountToken", apiAccessToken)
        studentData.put("accountTokenTime", apiTokenExpiryTime)
        studentData.put("accountRefreshToken", apiRefreshToken)
        profile.studentData = studentData
        return profile
    }

    /// `LibrusFirstLogin`
    func firstLogin() async throws {
        if mode == .librusEmail {
            data.progress(0.1, "Logowanie do LIBRUS Rodzina…")
            let (json, response) = try await withRetry { () -> (JSON, HTTPResponse) in
                try await login(.portal)
                return try await portalGet(LibrusConst.accountsURL, tag: "LibrusFirstLogin")
            }
            data.progress(0.8, "Pobieranie listy kont…")
            data.firstLoginProfiles = try profilesFromPortalAccounts(json, response: response.text)
        } else {
            data.progress(0.1, "Logowanie do Librusa…")
            let json = try await withRetry { () -> JSON in
                try await login(.api)
                return try await apiGet("Me", tag: "LibrusFirstLogin")
            }
            data.progress(0.8, "Pobieranie danych konta…")
            data.firstLoginProfiles = [profileFromMe(json)]
        }
        data.progress(1)
    }
}
