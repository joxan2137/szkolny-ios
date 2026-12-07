//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiedniki `data/hebe/VulcanHebeExams.kt` i `data/hebe/VulcanHebeHomework.kt`.
//

import Foundation
import SzkolnyKit

extension VulcanHebe {
    /// Godzina rozpoczęcia lekcji danego przedmiotu w danym dniu (z bieżącej synchronizacji lub zapisanego planu).
    func lessonStartTime(date: SDate, subjectId: Int64) -> STime? {
        let candidates = data.lessons + (data.existing?.lessons ?? [])
        return candidates.first { $0.date == date && $0.subjectId == subjectId }?.startTime
    }

    // MARK: Sprawdziany

    func syncExams(lastSync: Int64?) async throws {
        let list = try await apiGetList(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeExams), endpoint: VulcanApi.exams,
                                        filterType: .byPupil, lastSync: lastSync).list
        processExams(list)
        data.setSyncNext(VulcanEndpoint.hebeExams, syncIn: SYNC_ALWAYS)
    }

    func processExams(_ list: [JSON]) {
        for exam in list {
            guard let id = exam.getLong("Id"), let eventDate = getDate(exam, "Deadline") else { continue }
            let subjectId = getSubjectId(exam, "Subject") ?? -1
            let teacherId = getTeacherId(exam, "Creator") ?? -1
            let teamId = getTeamId(exam, "Distribution") ?? getClassId(exam, "Class") ?? data.teamClass?.id ?? -1
            let topic = exam.getString("Content")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            guard isCurrentYear(eventDate) else { continue }

            let type: Int64
            switch exam.getString("Type") {
            case "Praca klasowa", "Sprawdzian": type = Event.typeExam
            case "Kartkówka": type = Event.typeShortQuiz
            default: type = Event.typeDefault
            }

            let event = Event(profileId: profileId, id: id, date: eventDate,
                              time: lessonStartTime(date: eventDate, subjectId: subjectId), topic: topic, color: nil,
                              type: type, teacherId: teacherId, subjectId: subjectId, teamId: teamId,
                              addedDate: getDateTime(exam, "DateCreated"))
            data.events.append(event)
            data.addMetadata(.event, id)
        }
    }

    // MARK: Zadania domowe

    func syncHomework(lastSync: Int64?) async throws {
        let list = try await apiGetList(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeHomework), endpoint: VulcanApi.homework,
                                        filterType: .byPupil, lastSync: lastSync).list
        processHomework(list)
        data.setSyncNext(VulcanEndpoint.hebeHomework, syncIn: SYNC_ALWAYS)
    }

    func processHomework(_ list: [JSON]) {
        for homework in list {
            guard let id = homework.getLong("IdHomework"), let eventDate = getDate(homework, "Deadline") else { continue }
            let subjectId = getSubjectId(homework, "Subject") ?? -1
            let teacherId = getTeacherId(homework, "Creator") ?? -1
            let teamId = data.teamClass?.id ?? -1
            let topic = homework.getString("Content")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            guard isCurrentYear(eventDate) else { continue }

            var event = Event(profileId: profileId, id: id, date: eventDate,
                              time: lessonStartTime(date: eventDate, subjectId: subjectId), topic: topic, color: nil,
                              type: Event.typeHomework, teacherId: teacherId, subjectId: subjectId, teamId: teamId,
                              addedDate: getDateTime(homework, "DateCreated"))

            for attachment in (homework.getJsonArray("Attachments") ?? []) where attachment.isObject {
                guard let fileName = attachment.getString("Name"), let url = attachment.getString("Link") else { continue }
                let attachmentName = "\(fileName):\(url)"
                event.addAttachment(id: attachmentName.crc32, name: attachmentName)
            }

            data.events.append(event)
            data.addMetadata(.homework, id)
        }
    }
}
