//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Endpointy API Librusa: terminarz, wywiadówki, nieobecności nauczycieli, szczęśliwy numerek,
// uwagi, frekwencja, ogłoszenia.
//

import Foundation
import SzkolnyKit

extension LibrusContext {
    private var isEmptyProfile: Bool { profile?.empty ?? false }

    // MARK: Terminarz

    /// `LibrusApiEventTypes` (`HomeWorks/Categories`)
    func parseEventTypes(_ json: JSON) {
        for type in json.librusObjects("Categories") {
            guard let id = type.getLong("Id") else { continue }
            let name = type.getString("Name") ?? ""
            let color = LibrusConst.color(type.getJsonObject("Color")?.getInt("Id"))
            data.eventTypes[id] = EventType(profileId: profileId, id: id, name: name, color: color)
        }
        data.setSyncNext(LibrusEndpoint.apiEventTypes, syncIn: 4 * LibrusConst.day)
    }

    /// `LibrusApiEvents` (`HomeWorks`)
    func parseEvents(_ json: JSON) {
        for event in json.librusObjects("HomeWorks") {
            guard let id = event.getLong("Id"), let eventDate = SDate.fromYmd(event.getString("Date")) else { continue }
            var topic = event.getString("Content")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let type = event.getJsonObject("Category")?.getLong("Id") ?? -1
            let teacherId = event.getJsonObject("CreatedBy")?.getLong("Id") ?? -1
            let subjectId = event.getJsonObject("Subject")?.getLong("Id") ?? -1
            let teamId = event.getJsonObject("Class")?.getLong("Id") ?? -1
            let lessonNo = event.getInt("LessonNo")
            let lessonRange = lessonNo.flatMap { no in data.lessonRanges.values.singleOrNil { $0.lessonNumber == no } }
            let startTime = lessonRange?.startTime ?? STime.fromHm(event.getString("TimeFrom"))
            let addedDate = LibrusUtil.isoMillis(event.getString("AddDate"))
            if let online = event.getJsonObject("onlineLessonUrl") {
                let text = online.getString("text").map { "\($0) - " } ?? ""
                topic += "\n\n\(text)\(online.getString("url") ?? "null")"
            }
            data.events.append(Event(profileId: profileId, id: id, date: eventDate, time: startTime, topic: topic, color: nil,
                                     type: type, teacherId: teacherId, subjectId: subjectId, teamId: teamId,
                                     addedDate: addedDate))
            data.metadata.append(Metadata(profileId: profileId, thingType: .event, thingId: id,
                                          seen: isEmptyProfile, notified: isEmptyProfile))
        }
        data.toRemove.append(.eventsFutureExceptTypes([Event.typeHomework, Event.typePtMeeting]))
        data.setSyncNext(LibrusEndpoint.apiEvents, syncIn: SYNC_ALWAYS)
    }

    /// `LibrusApiHomework` (`HomeWorkAssignments`) — w oryginale nieużywany (zadania pobierane ze Synergii).
    func parseHomeworkAssignments(_ json: JSON) {
        for homework in json.librusObjects("HomeWorkAssignments") {
            guard let id = homework.getLong("Id"), let date = SDate.fromYmd(homework.getString("DueDate")) else { continue }
            let topic = "\(homework.getString("Topic") ?? "null")\n\(homework.getString("Text") ?? "null")"
            let teacherId = homework.getJsonObject("Teacher")?.getLong("Id") ?? -1
            let addedDate = SDate.fromYmd(homework.getString("Date"))?.millis ?? currentTimeMillis()
            data.events.append(Event(profileId: profileId, id: id, date: date, time: nil, topic: topic, color: nil,
                                     type: Event.typeHomework, teacherId: teacherId, subjectId: -1, teamId: -1,
                                     addedDate: addedDate))
            data.metadata.append(Metadata(profileId: profileId, thingType: .homework, thingId: id,
                                          seen: isEmptyProfile, notified: isEmptyProfile))
        }
        data.toRemove.append(.eventsFutureWithType(Event.typeHomework))
        data.setSyncNext(LibrusEndpoint.apiHomework, syncIn: SYNC_ALWAYS)
    }

    /// `LibrusApiPtMeetings` (`ParentTeacherConferences`)
    func parsePtMeetings(_ json: JSON) {
        for meeting in json.librusObjects("ParentTeacherConferences") {
            guard let id = meeting.getLong("Id"), let date = SDate.fromYmd(meeting.getString("Date")) else { continue }
            let topic = meeting.getString("Topic") ?? ""
            let teacherId = meeting.getJsonObject("Teacher")?.getLong("Id") ?? -1
            let time = meeting.getString("Time").flatMap { $0 == "00:00:00" ? nil : STime.fromHms($0) }
            data.events.append(Event(profileId: profileId, id: id, date: date, time: time, topic: topic, color: nil,
                                     type: Event.typePtMeeting, teacherId: teacherId, subjectId: -1,
                                     teamId: data.teamClass?.id ?? -1))
            data.metadata.append(Metadata(profileId: profileId, thingType: .event, thingId: id,
                                          seen: isEmptyProfile, notified: isEmptyProfile))
        }
        data.toRemove.append(.eventsFutureWithType(Event.typePtMeeting))
        data.setSyncNext(LibrusEndpoint.apiPtMeetings, syncIn: 12 * LibrusConst.hour)
    }

    /// `LibrusApiTeacherFreeDays` (`TeacherFreeDays`)
    func parseTeacherFreeDays(_ json: JSON) {
        for absence in json.librusObjects("TeacherFreeDays") {
            guard let id = absence.getLong("Id"),
                  let teacherId = absence.getJsonObject("Teacher")?.getLong("Id"),
                  let dateFrom = SDate.fromYmd(absence.getString("DateFrom")),
                  let dateTo = SDate.fromYmd(absence.getString("DateTo")) else { continue }
            data.teacherAbsences.append(TeacherAbsence(
                profileId: profileId, id: id, type: -1, name: nil, dateFrom: dateFrom, dateTo: dateTo,
                timeFrom: STime.fromHms(absence.getString("TimeFrom")), timeTo: STime.fromHms(absence.getString("TimeTo")),
                teacherId: teacherId))
            data.metadata.append(Metadata(profileId: profileId, thingType: .teacherAbsence, thingId: id,
                                          seen: true, notified: isEmptyProfile))
        }
        data.setSyncNext(LibrusEndpoint.apiTeacherFreeDays, syncIn: 6 * LibrusConst.hour, forceFeature: .agenda)
    }

    // MARK: Szczęśliwy numerek

    /// `LibrusApiLuckyNumber` (`LuckyNumbers`)
    func parseLuckyNumber(_ json: JSON) {
        var nextSync = currentTimeMillis() + 2 * LibrusConst.day * 1000
        if let lucky = json.getJsonObject("LuckyNumber") {
            let today = SDate.today
            let date = SDate.fromYmd(lucky.getString("LuckyNumberDay")) ?? today
            let number = lucky.getInt("LuckyNumber") ?? -1
            if date >= today {
                nextSync = date.combine(with: STime(15, 0, 0))
            } else {
                nextSync = currentTimeMillis() + 6 * LibrusConst.hour * 1000
            }
            data.luckyNumbers.append(LuckyNumber(profileId: profileId, date: date, number: number))
            data.metadata.append(Metadata(profileId: profileId, thingType: .luckyNumber, thingId: Int64(date.value),
                                          seen: true, notified: isEmptyProfile))
        }
        data.setSyncNext(LibrusEndpoint.apiLuckyNumber, syncAt: nextSync)
    }

    // MARK: Uwagi

    /// `LibrusApiNoticeTypes` (`Notes/Categories`)
    func parseNoticeTypes(_ json: JSON) {
        for type in json.librusObjects("Categories") {
            guard let id = type.getLong("Id") else { continue }
            data.noticeTypes[id] = NoticeType(profileId: profileId, id: id, name: type.getString("CategoryName") ?? "")
        }
        data.setSyncNext(LibrusEndpoint.apiNoticeTypes, syncIn: 4 * LibrusConst.day)
    }

    /// `LibrusApiNotices` (`Notes`)
    func parseNotices(_ json: JSON) {
        for note in json.librusObjects("Notes") {
            guard let id = note.getLong("Id"), let date = SDate.fromYmd(note.getString("Date")) else { continue }
            let text = note.getString("Text") ?? ""
            let categoryId = note.getJsonObject("Category")?.getLong("Id") ?? -1
            let teacherId = note.getJsonObject("Teacher")?.getLong("Id") ?? -1
            let type: Int
            switch note.getInt("Positive") {
            case 0: type = Notice.typeNegative
            case 1: type = Notice.typePositive
            default: type = Notice.typeNeutral
            }
            data.notices.append(Notice(profileId: profileId, id: id, type: type, semester: profile?.semester(for: date) ?? 1,
                                       text: text, category: data.noticeTypes[categoryId]?.name ?? "", points: nil,
                                       teacherId: teacherId, addedDate: date.millis))
            data.metadata.append(Metadata(profileId: profileId, thingType: .notice, thingId: id,
                                          seen: isEmptyProfile, notified: isEmptyProfile))
        }
        data.setSyncNext(LibrusEndpoint.apiNotices, syncIn: SYNC_ALWAYS)
    }

    // MARK: Frekwencja

    /// `LibrusApiAttendanceTypes` (`Attendances/Types`)
    func parseAttendanceTypes(_ json: JSON) {
        for type in json.librusObjects("Types") {
            guard let id = type.getLong("Id") else { continue }
            let typeName = type.getString("Name") ?? ""
            let typeSymbol = type.getString("Short") ?? ""
            let typeColor = type.getString("ColorRGB").flatMap { Colors.fromCss("#\($0)") }
            let isStandard = type.getBoolean("Standard") ?? false
            let baseType: Int
            switch type.getJsonObject("StandardType")?.getLong("Id") ?? id {
            case 1: baseType = Attendance.typeAbsent
            case 2: baseType = Attendance.typeBelated
            case 3: baseType = Attendance.typeAbsentExcused
            case 4: baseType = Attendance.typeReleased
            default: baseType = isStandard ? Attendance.typePresent : Attendance.typePresentCustom
            }
            let typeShort = isStandard ? LibrusUtil.attendanceTypeShort(baseType) : typeSymbol
            data.attendanceTypes[id] = AttendanceType(profileId: profileId, id: id, baseType: baseType, typeName: typeName,
                                                      typeShort: typeShort, typeSymbol: typeSymbol, typeColor: typeColor)
        }
        data.setSyncNext(LibrusEndpoint.apiAttendanceTypes, syncIn: 2 * LibrusConst.day)
    }

    /// `LibrusApiAttendances` (`Attendances`)
    func parseAttendances(_ json: JSON) {
        for attendance in json.librusObjects("Attendances") {
            guard let idString = attendance.getString("Id"),
                  let id = Int64(idString.replacingRegex("[^\\d]", with: "")),
                  let lessonNo = attendance.getInt("LessonNo"),
                  let date = SDate.fromYmd(attendance.getString("Date")),
                  let semester = attendance.getInt("Semester"),
                  let typeId = attendance.getJsonObject("Type")?.getLong("Id"),
                  let addDate = attendance.getString("AddDate") else { continue }
            let lessonId = attendance.getJsonObject("Lesson")?.getLong("Id") ?? -1
            let teacherId = attendance.getJsonObject("AddedBy")?.getLong("Id")
            let type = data.attendanceTypes[typeId]
            let startTime = data.lessonRanges[lessonNo]?.startTime
            let lesson = lessonId != -1 ? librusLesson(lessonId) : nil
            var a = Attendance(profileId: profileId, id: id, baseType: type?.baseType ?? Attendance.typeUnknown,
                               typeName: type?.typeName ?? "nieznany rodzaj", typeShort: type?.typeShort ?? "?",
                               typeSymbol: type?.typeSymbol ?? "?", typeColor: type?.typeColor, date: date,
                               startTime: startTime, semester: semester,
                               teacherId: teacherId ?? lesson?.teacherId ?? -1, subjectId: lesson?.subjectId ?? -1,
                               addedDate: LibrusUtil.isoMillis(addDate))
            a.lessonNumber = lessonNo
            data.attendances.append(a)
            if type?.baseType != Attendance.typePresent {
                let seen = isEmptyProfile || type?.baseType == Attendance.typePresentCustom || type?.baseType == Attendance.typeUnknown
                data.metadata.append(Metadata(profileId: profileId, thingType: .attendance, thingId: id, seen: seen, notified: seen))
            }
        }
        data.setSyncNext(LibrusEndpoint.apiAttendances, syncIn: SYNC_ALWAYS)
    }

    // MARK: Ogłoszenia

    /// `LibrusApiAnnouncements` (`SchoolNotices`)
    func parseAnnouncements(_ json: JSON) {
        guard let profile else { return }
        for item in json.librusObjects("SchoolNotices") {
            guard let longId = item.getString("Id") else { continue }
            let id = longId.crc32
            let read = item.getBoolean("WasRead") ?? false
            var a = Announcement(profileId: profileId, id: id, subject: item.getString("Subject") ?? "",
                                 text: item.getString("Content") ?? "",
                                 startDate: SDate.fromYmd(item.getString("StartDate")),
                                 endDate: SDate.fromYmd(item.getString("EndDate")),
                                 teacherId: item.getJsonObject("AddedBy")?.getLong("Id") ?? -1,
                                 addedDate: item.getString("CreationDate").map { LibrusUtil.isoMillis($0) } ?? currentTimeMillis())
            a.idString = longId
            data.announcements.append(a)
            setSeenMetadata(.announcement, id, seen: read, notified: profile.empty || read)
        }
        data.setSyncNext(LibrusEndpoint.apiAnnouncements, syncIn: SYNC_ALWAYS)
    }
}
