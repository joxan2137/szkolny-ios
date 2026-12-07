//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiednik `data/hebe/VulcanHebeTimetable.kt`: plan lekcji (dwa tygodnie) wraz ze zmianami i przesunięciami.
//

import Foundation
import SzkolnyKit

extension VulcanHebe {
    /// Zakres dat planu lekcji: tydzień z argumentu `weekStart` (lub poprzedni/bieżący) + 13 dni.
    func timetableRange(today: SDate = .today) -> (from: SDate, to: SDate) {
        var previousWeekStart = today.weekStart.adding(days: -7)
        if today.weekDay > 4 {
            previousWeekStart = previousWeekStart.adding(days: 7)
        }
        let dateFrom = SDate.fromYmd(data.arguments?.getString("weekStart")) ?? previousWeekStart
        return (dateFrom, dateFrom.adding(days: 13))
    }

    func syncTimetable() async throws {
        let tag = VulcanEndpoint.tag(VulcanEndpoint.hebeTimetable)
        let (dateFrom, dateTo) = timetableRange()
        let lessons = try await apiGetList(tag: tag, endpoint: VulcanApi.timetable, filterType: .byPupil,
                                           dateFrom: dateFrom, dateTo: dateTo, lastSync: 0).list
        let changes = try await apiGetList(tag: tag, endpoint: VulcanApi.timetableChanges, filterType: .byPupil,
                                           dateFrom: dateFrom, dateTo: dateTo, lastSync: 0).list
        processTimetable(lessons: lessons, changes: changes, dateFrom: dateFrom, dateTo: dateTo)
        data.setSyncNext(VulcanEndpoint.hebeTimetable, syncIn: SYNC_ALWAYS)
    }

    func processTimetable(lessons: [JSON], changes: [JSON], dateFrom: SDate, dateTo: SDate) {
        var lessonList: [Lesson] = []
        var lessonDates = Set<Int>()
        let today = SDate.today

        for lessonJson in lessons {
            guard lessonJson.getBoolean("Visible") == true,
                  let pair = buildLesson(changes: changes, json: lessonJson) else { continue }
            var lessonObject = pair.0
            var lessonShift = pair.1

            lessonObject.id = lessonObject.buildId()
            lessonObject.ownerId = lessonObject.buildOwnerId()
            if var s = lessonShift {
                s.id = s.buildId()
                s.ownerId = s.buildOwnerId()
                lessonShift = s
            }

            // metadane zmiany (Android dodaje je z ID -1, przed nadaniem ID — tu po nadaniu)
            let changed = lessonShift ?? (lessonObject.type != Lesson.typeNormal ? lessonObject : nil)
            if let changed, let lessonDate = changed.displayDate {
                let seen = (profile?.empty ?? true) || lessonDate < today
                data.addMetadata(.lessonChange, changed.id, seen: seen, notified: seen)
            }

            lessonList.append(lessonObject)
            if let lessonShift { lessonList.append(lessonShift) }

            if let d = lessonObject.displayDate { lessonDates.insert(d.value) }
            if let d = lessonShift?.displayDate { lessonDates.insert(d.value) }
        }

        // zmiany spowodowane przesunięciem lekcji → odwołanie
        for lesson in lessonList where lesson.type == Lesson.typeShiftedTarget {
            if let i = lessonList.firstIndex(where: {
                $0.oldDate == lesson.date && $0.oldLessonNumber == lesson.lessonNumber && $0.type == Lesson.typeChange
            }) {
                lessonList[i].type = Lesson.typeCancelled
                lessonList[i].date = nil
                lessonList[i].lessonNumber = nil
                lessonList[i].startTime = nil
                lessonList[i].endTime = nil
                lessonList[i].subjectId = nil
                lessonList[i].teacherId = nil
                lessonList[i].teamId = nil
                lessonList[i].classroom = nil
            }
        }

        // dni bez lekcji
        var date = dateFrom
        while date <= dateTo {
            if !lessonDates.contains(date.value) {
                var noLessons = Lesson(profileId: profileId, id: Int64(date.value))
                noLessons.type = Lesson.typeNoLessons
                noLessons.date = date
                lessonList.append(noLessons)
            }
            date = date.adding(days: 1)
        }

        data.toRemove.append(.timetableBetween(dateFrom, dateTo))
        data.lessons.append(contentsOf: lessonList)
    }

    private func buildLesson(changes: [JSON], json: JSON) -> (Lesson, Lesson?)? {
        var lesson = Lesson(profileId: profileId, id: -1)
        var lessonShift: Lesson?

        guard let lessonDate = getDate(json, "Date") else { return nil }
        let lessonRange = getLessonRange(json, "TimeSlot")
        let startTime = lessonRange?.startTime
        let endTime = lessonRange?.endTime
        let teacherId = getTeacherId(json, "TeacherPrimary")
        let classroom = json.getJsonObject("Room")?.getString("Code")
        let subjectId = getSubjectId(json, "Subject")
        let teamId = getTeamId(json, "Distribution") ?? getClassId(json, "Clazz") ?? data.teamClass?.id ?? -1

        let change = json.getJsonObject("Change")
        let changeId = change?.getInt("Id")
        let type: Int
        switch change?.getInt("Type") {
        case 1: type = Lesson.typeCancelled
        case 2: type = Lesson.typeChange
        case 3: type = Lesson.typeShiftedSource
        case 4: type = Lesson.typeCancelled // TODO (Android): powód odwołania
        default: type = Lesson.typeNormal
        }

        lesson.type = type
        if type == Lesson.typeNormal {
            lesson.date = lessonDate
            lesson.lessonNumber = lessonRange?.lessonNumber
            lesson.startTime = startTime
            lesson.endTime = endTime
            lesson.subjectId = subjectId
            lesson.teacherId = teacherId
            lesson.teamId = teamId
            lesson.classroom = classroom
        } else {
            lesson.oldDate = lessonDate
            lesson.oldLessonNumber = lessonRange?.lessonNumber
            lesson.oldStartTime = startTime
            lesson.oldEndTime = endTime
            lesson.oldSubjectId = subjectId
            lesson.oldTeacherId = teacherId
            lesson.oldTeamId = teamId
            lesson.oldClassroom = classroom
        }

        if type == Lesson.typeChange || type == Lesson.typeShiftedSource {
            guard let changeJson = changes.first(where: { $0.getInt("Id") == changeId }),
                  let changeLessonDate = getDate(changeJson, "LessonDate") else {
                return (lesson, nil)
            }
            let changeLessonRange = getLessonRange(changeJson, "TimeSlot") ?? lessonRange
            let changeStartTime = changeLessonRange?.startTime
            let changeEndTime = changeLessonRange?.endTime
            let changeTeacherId = getTeacherId(changeJson, "TeacherPrimary") ?? teacherId
            let changeClassroom = changeJson.getJsonObject("Room")?.getString("Code") ?? classroom
            let changeSubjectId = getSubjectId(changeJson, "Subject") ?? subjectId
            // (jak na Androidzie — zespół z lekcji źródłowej)
            let changeTeamId = getTeamId(json, "Distribution") ?? getClassId(json, "Clazz") ?? teamId

            func applyChange(_ l: inout Lesson) {
                l.date = changeLessonDate
                l.lessonNumber = changeLessonRange?.lessonNumber
                l.startTime = changeStartTime
                l.endTime = changeEndTime
                l.subjectId = changeSubjectId
                l.teacherId = changeTeacherId
                l.teamId = changeTeamId
                l.classroom = changeClassroom
            }

            if type == Lesson.typeChange {
                applyChange(&lesson)
            } else {
                // lekcja przesunięta
                var shift = Lesson(profileId: profileId, id: -1)
                shift.type = Lesson.typeShiftedTarget
                // lekcja źródłowa — data docelowa
                lesson.date = changeLessonDate
                lesson.lessonNumber = changeLessonRange?.lessonNumber
                lesson.startTime = changeStartTime
                lesson.endTime = changeEndTime
                // lekcja docelowa — data źródłowa
                shift.oldDate = lessonDate
                shift.oldLessonNumber = lessonRange?.lessonNumber
                shift.oldStartTime = startTime
                shift.oldEndTime = endTime
                applyChange(&shift)
                lessonShift = shift
            }
        }
        return (lesson, lessonShift)
    }
}
