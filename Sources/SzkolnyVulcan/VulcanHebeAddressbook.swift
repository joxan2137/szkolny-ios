//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiedniki `data/hebe/VulcanHebeAddressbook.kt`, `VulcanHebeAddressbook2.kt`, `VulcanHebeTeachers.kt`,
// `VulcanHebeMessageBoxes.kt` i `VulcanHebePushConfig.kt`.
//

import Foundation
import SzkolnyKit

extension VulcanHebe {
    // MARK: Książka adresowa (pracownicy, rodzice, uczniowie)

    func syncAddressbook(lastSync: Int64?) async throws {
        let (list, status) = try await apiGetList(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeAddressbook),
                                                  endpoint: VulcanApi.addressbook, filterType: .byPerson,
                                                  lastSync: lastSync, includeFilterType: false, allow404: true)
        if status != 404 {
            processAddressbook(list)
        }
        data.setSyncNext(VulcanEndpoint.hebeAddressbook, syncIn: 2 * 24 * 3600)
    }

    private func removeUnitName(_ s: String, _ unitName: String?) -> String {
        guard let unit = unitName ?? session.schoolShort else { return s }
        return s.replacingOccurrences(of: "(\(unit))", with: "").trimmingCharacters(in: .whitespaces)
    }

    func processAddressbook(_ list: [JSON]) {
        for person in list {
            guard let id = person.getString("Id") else { continue }
            let parts = id.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
            guard let idLong = parts[safe: 1].flatMap({ Int64($0) }) else { continue }
            let typeBase: Int
            switch parts[safe: 0] {
            case "e": typeBase = Teacher.typeTeacher
            case "c": typeBase = Teacher.typeParent
            case "p": typeBase = Teacher.typeStudent
            default: typeBase = Teacher.typeOther
            }

            let name = person.getString("Name") ?? ""
            let surname = person.getString("Surname") ?? ""
            let namePrefix = "\(surname) \(name) - "

            var teacher = data.teachers[idLong] ?? Teacher(profileId: profileId, id: idLong, name: name, surname: surname)

            for role in (person.getJsonArray("Roles") ?? []) where role.isObject {
                var roleText: String?
                let unitName = role.getString("ConstituentUnitSymbol")
                func address() -> String? {
                    guard let a = role.getString("Address") else { return nil }
                    var s = removeUnitName(a, unitName)
                    if s.hasPrefix(namePrefix) { s.removeFirst(namePrefix.count) }
                    return s.trimmingCharacters(in: .whitespaces)
                }
                let personType: Int
                switch role.getInt("RoleOrder") {
                case 0: // Wychowawca
                    roleText = role.getString("ClassSymbol").map { removeUnitName($0, unitName) }
                    personType = Teacher.typeEducator
                case 1: // Nauczyciel
                    personType = Teacher.typeTeacher
                case 2: // Pracownik
                    continue
                case 3: // Rada rodziców
                    roleText = address()
                    personType = Teacher.typeParentsCouncil
                case 5:
                    roleText = role.getString("RoleName").map { "\($0) - \(address() ?? "null")" }
                    personType = Teacher.typeStudent
                default:
                    personType = Teacher.typeOther
                }
                teacher.setTeacherType(personType)
                if let roleText { teacher.typeDescription = roleText }
            }

            if teacher.type == 0 { teacher.setTeacherType(typeBase) }
            data.teachers[idLong] = teacher
        }
    }

    // MARK: Książka adresowa skrzynki wiadomości (odbiorcy)

    func syncAddressbook2(lastSync: Int64?) async throws {
        guard let messageBox = session.messageBoxKey else {
            data.setSyncNext(VulcanEndpoint.hebeAddressbook2, syncIn: 30 * 60)
            return
        }
        let list = try await apiGetList(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeAddressbook2),
                                        endpoint: VulcanApi.messageBoxAddressbook, filterType: .byMessageBox,
                                        lastSync: lastSync, messageBox: messageBox, includeFilterType: false).list
        processAddressbook2(list)
        data.setSyncNext(VulcanEndpoint.hebeAddressbook2, syncIn: 2 * 24 * 3600)
    }

    func processAddressbook2(_ list: [JSON]) {
        for person in list {
            // typ wg grupy (P — pracownik, O — opiekun, U — uczeń) jest ustawiany w `getTeacherRecipient`
            getTeacherRecipient(person)
        }
    }

    // MARK: Nauczyciele i przedmioty

    func syncTeachers() async throws {
        let list = try await apiGetList(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeTeachers), endpoint: VulcanApi.teachers,
                                        filterType: .byPeriod, lastSync: 0).list
        processTeachers(list)
        data.setSyncNext(VulcanEndpoint.hebeTeachers, syncIn: 2 * 24 * 3600)
    }

    func processTeachers(_ list: [JSON]) {
        for person in list {
            guard let subjectName = person.getString("Description"), subjectName.notBlankOrNil != nil else { continue }
            let fullName: String
            if let name = person.getString("Name") {
                fullName = "\(name) \(person.getString("Surname") ?? "")".trimmingCharacters(in: .whitespaces)
            } else if let displayName = person.getString("DisplayName") {
                fullName = displayName
            } else {
                continue
            }
            var teacher = data.getTeacherByFirstLast(fullName)
            switch subjectName {
            case "Pedagog": teacher.setTeacherType(Teacher.typePedagogue)
            case "Dyrektor": teacher.setTeacherType(Teacher.typePrincipal)
            default: teacher.addSubject(data.getSubject(id: nil, name: subjectName).id)
            }
            data.teachers[teacher.id] = teacher
        }
    }

    // MARK: Skrzynki wiadomości

    func syncMessageBoxes(lastSync: Int64?) async throws {
        let list = try await apiGetList(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeMessageBoxes),
                                        endpoint: VulcanApi.messageBox, lastSync: lastSync).list
        processMessageBoxes(list)
        data.setSyncNext(VulcanEndpoint.hebeMessageBoxes, syncIn: 7 * 24 * 3600)
    }

    func processMessageBoxes(_ list: [JSON]) {
        if let studentName = profile?.studentNameLong,
           let box = list.first(where: { $0.getString("Name")?.contains(studentName) == true }) {
            session.messageBoxKey = box.getString("GlobalKey")
            session.messageBoxName = box.getString("Name")
        } else if let box = list.first {
            session.messageBoxKey = box.getString("GlobalKey")
            session.messageBoxName = box.getString("Name")
        }
    }

    // MARK: Powiadomienia push

    func syncPushConfig() async throws {
        try await apiPost(tag: VulcanEndpoint.tag(VulcanEndpoint.hebePushConfig), endpoint: VulcanApi.pushAll,
                          payload: "on")
        // synchronizuj zawsze — o wykonaniu decyduje `shouldConfigurePush` (zapamiętany token)
        data.setSyncNext(VulcanEndpoint.hebePushConfig, syncIn: SYNC_ALWAYS)
        data.profile?.putStudentData("hebePushToken", VulcanEdziennik.firebaseToken)
    }
}
