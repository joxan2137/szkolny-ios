//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiednik `data/hebe/VulcanHebeMain.kt`: lista uczniów (`register/hebe`) — tworzenie profili przy
// pierwszym logowaniu i aktualizacja danych ucznia (okresy, klasa, kontekst) przy synchronizacji.
//

import Foundation
import SzkolnyKit

extension VulcanHebe {
    /// Pobiera uczniów. Bez profilu (pierwsze logowanie) zwraca nowe profile; z profilem — aktualizuje go.
    @discardableResult
    func getStudents(loginStoreId: Int) async throws -> [Profile] {
        let response = try await apiGet(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeMain), endpoint: VulcanApi.main,
                                        query: [("lastSyncDate", "null")], baseUrl: profile == nil)
        return processStudents(response.envelope?.arrayValue ?? [], loginStoreId: loginStoreId)
    }

    @discardableResult
    func processStudents(_ students: [JSON], loginStoreId: Int) -> [Profile] {
        var profiles: [Profile] = []
        var nextProfileId = loginStoreId

        for student in students where student.isObject {
            let pupil = student.getJsonObject("Pupil")
            guard let studentId = pupil?.getInt("Id") else { continue }

            // przy synchronizacji — tylko uczeń tego profilu
            if profile != nil && session.studentId != studentId { continue }

            let unit = student.getJsonObject("Unit")
            let constituentUnit = student.getJsonObject("ConstituentUnit")
            let login = student.getJsonObject("Login")
            let periods = (student.getJsonArray("Periods") ?? []).filter(\.isObject)

            guard let period = periods.first(where: { $0.getBoolean("Current") ?? false }),
                  let periodLevel = period.getInt("Level") else { continue }
            let semester1 = periods.first { $0.getInt("Level") == periodLevel && $0.getInt("Number") == 1 }
            let semester2 = periods.first { $0.getInt("Level") == periodLevel && $0.getInt("Number") == 2 }

            guard let schoolSymbol = unit?.getString("Symbol"),
                  let schoolShort = constituentUnit?.getString("Short") else { continue }
            let schoolCode = "\(session.symbol ?? "null")_\(schoolSymbol)"

            guard let studentUnitId = unit?.getInt("Id"),
                  let studentConstituentId = constituentUnit?.getInt("Id"),
                  let studentLoginId = login?.getInt("Id"),
                  let studentClassName = student.getString("ClassDisplay") else { continue }
            let firstName = pupil?.getString("FirstName") ?? ""
            let lastName = pupil?.getString("Surname") ?? ""
            let studentNameLong = "\(firstName) \(lastName)".fixName()
            let studentNameShort = "\(firstName) \(lastName.first.map { "\($0)." } ?? "")".fixName()
            let userLogin = login?.getString("Value") ?? ""

            guard let studentSemesterId = period.getInt("Id"),
                  let studentSemesterNumber = period.getInt("Number") else { continue }

            let senderEntry = student.getJsonObject("SenderEntry")
            let hebeContext = student.getString("Context")

            let isParent = login?.getString("LoginRole")?.lowercased() == "opiekun"
            let accountName = isParent ? login?.getString("DisplayName")?.fixName() : nil

            let dateSemester1Start = SDate.fromYmd(semester1?.getJsonObject("Start")?.getString("Date"))
            let dateSemester2Start = SDate.fromYmd(semester2?.getJsonObject("Start")?.getString("Date"))
            let dateYearEnd = SDate.fromYmd(semester2?.getJsonObject("End")?.getString("Date"))

            var newProfile = profile ?? {
                let p = Profile(id: nextProfileId, loginStoreId: loginStoreId, loginStoreType: .vulcan,
                                name: studentNameLong, subname: userLogin, studentNameLong: studentNameLong,
                                studentNameShort: studentNameShort, accountName: accountName)
                nextProfileId += 1
                return p
            }()

            newProfile.studentClassName = studentClassName
            newProfile.putStudentData("symbol", session.symbol)
            newProfile.putStudentData("studentId", studentId)
            newProfile.putStudentData("studentUnitId", studentUnitId)
            newProfile.putStudentData("studentConstituentId", studentConstituentId)
            newProfile.putStudentData("studentLoginId", studentLoginId)
            newProfile.putStudentData("studentSemesterId", studentSemesterId)
            newProfile.putStudentData("studentSemesterNumber", studentSemesterNumber)
            newProfile.putStudentData("semester1Id", semester1?.getInt("Id") ?? 0)
            newProfile.putStudentData("semester2Id", semester2?.getInt("Id") ?? 0)
            newProfile.putStudentData("schoolSymbol", schoolSymbol)
            newProfile.putStudentData("schoolShort", schoolShort)
            newProfile.putStudentData("schoolName", schoolCode)
            newProfile.putStudentData("senderAddressName", senderEntry?.getString("Address"))
            newProfile.putStudentData("senderAddressHash", senderEntry?.getString("AddressHash"))
            newProfile.putStudentData("hebeContext", hebeContext)
            newProfile.userCode = "\(schoolCode):\(studentId)"

            if let dateSemester1Start {
                newProfile.dateSemester1Start = dateSemester1Start
                newProfile.studentSchoolYearStart = dateSemester1Start.year
            }
            if let dateSemester2Start { newProfile.dateSemester2Start = dateSemester2Start }
            if let dateYearEnd { newProfile.dateYearEnd = dateYearEnd }

            if profile != nil {
                data.profile = newProfile
                // domyślny zespół klasy
                data.getTeam(id: nil, name: studentClassName, schoolCode: schoolCode, isTeamClass: true)
                data.setSyncNext(VulcanEndpoint.hebeMain, syncIn: 24 * 3600)
            }
            profiles.append(newProfile)
        }
        return profiles
    }
}
