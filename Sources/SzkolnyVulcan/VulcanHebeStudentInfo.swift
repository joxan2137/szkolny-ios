//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiedniki `data/hebe/VulcanHebeAttendance.kt`, `VulcanHebeNotices.kt` i `VulcanHebeLuckyNumber.kt`.
//

import Foundation
import SzkolnyKit

extension VulcanHebe {
    // MARK: Frekwencja

    func syncAttendance(lastSync: Int64?) async throws {
        let semesterNumber = session.studentSemesterNumber
        let startDate = profile.map { semesterNumber == 1 ? $0.dateSemester1Start : $0.dateSemester2Start }
        let endDate = profile.map { semesterNumber == 1 ? $0.dateSemester2Start.adding(days: -1) : $0.dateYearEnd }
        let list = try await apiGetList(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeAttendance),
                                        endpoint: VulcanApi.attendance, filterType: .byPupil, dateFrom: startDate,
                                        dateTo: endDate, lastSync: lastSync).list
        processAttendance(list)
        data.setSyncNext(VulcanEndpoint.hebeAttendance, syncIn: SYNC_ALWAYS)
    }

    /// Typ bazowy obecności (`VulcanHebeAttendance.getBaseType`).
    static func attendanceBaseType(_ type: JSON) -> Int {
        let absent = type.getBoolean("Absence") ?? false
        let excused = type.getBoolean("AbsenceJustified") ?? false
        if absent {
            return excused ? Attendance.typeAbsentExcused : Attendance.typeAbsent
        }
        let belated = type.getBoolean("Late") ?? false
        let released = type.getBoolean("LegalAbsence") ?? false
        let present = type.getBoolean("Presence") ?? true
        if belated { return excused ? Attendance.typeBelatedExcused : Attendance.typeBelated }
        if released { return Attendance.typeReleased }
        if present { return type.getInt("CategoryId") != 1 ? Attendance.typePresentCustom : Attendance.typePresent }
        return Attendance.typeUnknown
    }

    /// Skrót typu (`AttendanceManager.getTypeShort`).
    static func attendanceTypeShort(_ baseType: Int) -> String {
        switch baseType {
        case Attendance.typePresent: return "ob"
        case Attendance.typePresentCustom: return "   "
        case Attendance.typeAbsent: return "nb"
        case Attendance.typeAbsentExcused: return "u"
        case Attendance.typeReleased: return "zw"
        case Attendance.typeBelated: return "sp"
        case Attendance.typeBelatedExcused: return "su"
        case Attendance.typeDayFree: return "w"
        default: return "?"
        }
    }

    func processAttendance(_ list: [JSON]) {
        guard let profile else { return }
        for attendance in list {
            guard let id = attendance.getLong("Id"), let type = attendance.getJsonObject("PresenceType") else { continue }
            let baseType = VulcanHebe.attendanceBaseType(type)
            guard let typeName = type.getString("Name"), let typeCategoryId = type.getLong("CategoryId"),
                  let typeSymbol = type.getString("Symbol") else { continue }
            let typeShort = (typeCategoryId == 6 || typeCategoryId == 8) ? typeSymbol : VulcanHebe.attendanceTypeShort(baseType)
            let typeColor: UInt32?
            switch typeCategoryId {
            case 1: typeColor = 0xffffffff // obecność
            case 2: typeColor = 0xffffa687 // nieobecność
            case 3: typeColor = 0xfffcc150 // nieobecność usprawiedliwiona
            case 4: typeColor = 0xffede049 // spóźnienie
            case 5: typeColor = 0xffbbdd5f // spóźnienie usprawiedliwione
            case 6: typeColor = 0xffa9c9fd // nieobecny z przyczyn szkolnych
            case 7: typeColor = 0xffddbbe5 // zwolniony
            case 8: typeColor = 0xffffffff // usunięty wpis
            default: typeColor = nil
            }
            guard let date = getDate(attendance, "Day") else { continue }
            let lessonRange = getLessonRange(attendance, "TimeSlot")
            let semester = profile.semester(for: date)
            // Android bierze same ID; tu dodatkowo tworzymy brakujących nauczycieli/przedmioty
            let teacherId = getTeacherId(attendance, "TeacherPrimary") ?? -1
            let subjectId = getSubjectId(attendance, "Subject") ?? -1
            let addedDate = getDateTime(attendance, "DateModify")
            let isCounted = attendance.getBoolean("CalculatePresence") ?? (baseType != Attendance.typeReleased)

            var object = Attendance(profileId: profileId, id: id, baseType: baseType, typeName: typeName,
                                    typeShort: typeShort, typeSymbol: typeSymbol,
                                    typeColor: typeColor.map { Int(Int32(bitPattern: $0)) }, date: date,
                                    startTime: lessonRange?.startTime, semester: semester, teacherId: teacherId,
                                    subjectId: subjectId, addedDate: addedDate)
            object.lessonTopic = attendance.getString("Topic")
            object.lessonNumber = lessonRange?.lessonNumber
            object.isCounted = isCounted
            data.attendances.append(object)

            if baseType != Attendance.typePresent {
                let seen = profile.empty || baseType == Attendance.typePresentCustom || baseType == Attendance.typeUnknown
                data.addMetadata(.attendance, id, seen: seen, notified: seen)
            }
        }
    }

    // MARK: Uwagi

    func syncNotices(lastSync: Int64?) async throws {
        let list = try await apiGetList(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeNotices), endpoint: VulcanApi.notices,
                                        filterType: .byPupil, lastSync: lastSync).list
        processNotices(list)
        data.setSyncNext(VulcanEndpoint.hebeNotices, syncIn: SYNC_ALWAYS)
    }

    func processNotices(_ list: [JSON]) {
        guard let profile else { return }
        var notices: [Notice] = []
        for notice in list {
            guard let id = notice.getLong("Id") else { continue }
            let type = notice.getBoolean("Positive") == true ? Notice.typePositive : Notice.typeNeutral
            guard let date = getDate(notice, "DateValid") else { continue }
            let semester = profile.semester(for: date)
            let text = notice.getString("Content") ?? ""
            let category = notice.getJsonObject("Category")?.getString("Name")
            let points = notice.getFloat("Points")
            let teacherId = getTeacherId(notice, "Creator") ?? -1
            let addedDate = getDateTime(notice, "DateModify")

            guard isCurrentYear(date) else { continue }

            notices.append(Notice(profileId: profileId, id: id, type: type, semester: semester, text: text,
                                  category: category, points: points, teacherId: teacherId, addedDate: addedDate))
            data.addMetadata(.notice, id)
        }
        guard !notices.isEmpty else { return }
        // `ProfileData.apply` zastępuje listę uwag w całości, a Hebe zwraca tylko zmienione od `lastSyncDate` —
        // dołączamy zapisane uwagi, których nie pobrano ponownie (na Androidzie: wstawianie po ID).
        let newIds = Set(notices.map(\.id))
        let base = data.notices.isEmpty ? (data.existing?.notices ?? []) : data.notices
        data.notices = base.filter { !newIds.contains($0.id) } + notices
    }

    // MARK: Szczęśliwy numerek

    func syncLuckyNumber() async throws {
        let today = SDate.today
        let response = try await apiGet(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeLuckyNumber),
                                        endpoint: VulcanApi.luckyNumber,
                                        query: [("constituentId", String(session.studentConstituentId)), ("day", today.stringYmd)])
        let nextSync = processLuckyNumber(response.envelope, today: today, now: STime.now)
        data.setSyncNext(VulcanEndpoint.hebeLuckyNumber, syncAt: nextSync)
    }

    /// Zwraca czas następnej synchronizacji.
    func processLuckyNumber(_ lucky: JSON?, today: SDate, now: STime) -> Int64 {
        // jutro, jeśli numerek jest ustawiony, jest weekend lub popołudnie
        var nextSync = today.adding(days: 1).millis
        if let lucky, lucky.isObject {
            let date = SDate.fromYmd(lucky.getString("Day")) ?? today
            let number = lucky.getInt("Number") ?? -1
            data.luckyNumbers.append(LuckyNumber(profileId: profileId, date: date, number: number))
            data.addMetadata(.luckyNumber, Int64(date.value), seen: true, notified: profile?.empty ?? false)
        } else if today.weekDay <= 4 && now.hour < 12 {
            // dni robocze, rano — przy każdej synchronizacji
            nextSync = SYNC_ALWAYS
        }
        return nextSync
    }
}
