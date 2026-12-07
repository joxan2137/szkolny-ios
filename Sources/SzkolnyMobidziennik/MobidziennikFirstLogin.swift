//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Mobidziennik — pierwsze logowanie (`MobidziennikFirstLogin`): jeden profil na każdego ucznia
// ze zrzutu bazy (konto rodzica może mieć kilkoro dzieci).
//

import Foundation
import SzkolnyKit

extension MobidziennikData {
    private static let firstLoginTag = "MobidziennikFirstLogin"

    func firstLogin() async throws -> [Profile] {
        try await loginWeb(force: true)
        let text = try await webGet(Self.firstLoginTag, "/api/zrzutbazy")
        guard text.contains(MobidziennikConst.tableSeparator) else {
            throw ApiError(.mobidziennikWebInvalidResponse, message: "MobiDziennik: błąd odpowiedzi serwera.",
                           response: text, tag: Self.firstLoginTag)
        }
        return parseFirstLogin(text)
    }

    func parseFirstLogin(_ text: String) -> [Profile] {
        let tables = Self.splitTables(text)
        let loginStore = data.loginStore

        // właściciel konta: jedyny użytkownik, który nie jest pracownikiem szkoły
        let accountNameLong: String? = tables[safe: 0]?
            .filter { !$0.isEmpty }
            .map(MobiParse.columns)
            .singleOrNil { $0.count > 1 && $0.col(1) != "*" }
            .map { "\($0.col(4)) \($0.col(5))".fixName() }

        var dateSemester1Start: SDate?
        var dateSemester2Start: SDate?
        var dateYearEnd: SDate?
        for row in tables[safe: 3] ?? [] where !row.isEmpty {
            let cols = MobiParse.columns(row)
            switch cols.col(1) {
            case "semestr1_poczatek": dateSemester1Start = MobiParse.date(cols.col(3))
            case "semestr2_poczatek": dateSemester2Start = MobiParse.date(cols.col(3))
            case "koniec_roku_szkolnego": dateYearEnd = MobiParse.date(cols.col(3))
            default: break
            }
        }

        var profiles: [Profile] = []
        var nextId = loginStore.id
        for row in tables[safe: 8] ?? [] where !row.isEmpty {
            let student = MobiParse.columns(row)
            // drugi wiersz każdego ucznia ma tylko dwie kolumny
            guard student.count > 2, let studentId = Int(student.col(0)) else { continue }

            let firstName = student.col(2)
            let lastName = student.col(4)
            let studentNameLong = "\(firstName) \(lastName)".fixName()
            let studentNameShort = "\(firstName) \(lastName.first.map(String.init) ?? "").".fixName()
            let accountName = accountNameLong == studentNameLong ? nil : accountNameLong

            var profile = Profile(id: nextId, loginStoreId: loginStore.id, loginStoreType: .mobidziennik,
                                  name: studentNameLong, subname: username, studentNameLong: studentNameLong,
                                  studentNameShort: studentNameShort, accountName: accountName)
            nextId += 1
            profile.putStudentData("studentId", studentId)
            if let d = dateSemester1Start {
                profile.dateSemester1Start = d
                profile.studentSchoolYearStart = d.year
            }
            if let d = dateSemester2Start { profile.dateSemester2Start = d }
            if let d = dateYearEnd { profile.dateYearEnd = d }
            profile.userCode = "\(serverName ?? ""):\(username ?? ""):\(studentId)"
            profiles.append(profile)
        }
        return profiles
    }
}
