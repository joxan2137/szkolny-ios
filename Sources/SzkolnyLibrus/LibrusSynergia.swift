//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Strona WWW Synergii: informacje o uczniu, zadania domowe, wiadomości (zapasowo), ogłoszenia, załączniki.
//

import Foundation
import SwiftSoup
import SzkolnyKit

extension SwiftSoup.Element {
    /// Dziecko o danym indeksie lub `nil` (`child(i)` w SwiftSoup nie sprawdza zakresu).
    func childOrNil(_ index: Int) -> SwiftSoup.Element? { children().array()[safe: index] }
    var textOrEmpty: String { (try? text()) ?? "" }
    func attrOrEmpty(_ key: String) -> String { (try? attr(key)) ?? "" }
}

extension LibrusContext {
    // MARK: Informacje o uczniu

    /// `LibrusSynergiaInfo` (`informacja`) — numer w dzienniku.
    func parseSynergiaInfo(_ html: String) throws {
        let doc = try SwiftSoup.parse(html)
        if let info = try doc.select("table.form tbody").first()?.children().array(),
           let row = info[safe: 2],
           let number = Int((try row.select("td").text()).trimmingCharacters(in: .whitespaces)) {
            data.profile?.studentNumber = number
        }
        data.setSyncNext(LibrusEndpoint.synergiaInfo, syncIn: LibrusConst.month)
    }

    // MARK: Zadania domowe

    /// Parametry zapytania o listę zadań (`LibrusSynergiaHomework`).
    func synergiaHomeworkParameters() -> [(String, String)] {
        let today = SDate.today
        let from = (profile?.empty ?? true) ? (profile?.dateSemester1Start ?? today) : today
        return [("dataOd", from.stringYmd), ("dataDo", today.adding(days: 7).stringYmd), ("przedmiot", "-1")]
    }

    /// `LibrusSynergiaHomework` (`moje_zadania`)
    func parseSynergiaHomework(_ html: String) throws {
        guard let profile else { return }
        let doc = try SwiftSoup.parse(html)
        let today = SDate.today
        if let table = try doc.select("table.myHomeworkTable > tbody").first() {
            for row in table.children().array() {
                let cells = row.children().array()
                guard cells.count > 9 else { continue }
                let subjectName = cells[0].textOrEmpty.trimmingCharacters(in: .whitespaces)
                let subjectId = data.subjects.values.singleOrNil { $0.longName == subjectName }?.id ?? -1
                let teacherName = cells[1].textOrEmpty.trimmingCharacters(in: .whitespaces)
                let teacherId = data.teachers.values.singleOrNil { $0.fullName == teacherName }?.id ?? -1
                let topic = cells[2].textOrEmpty.trimmingCharacters(in: .whitespaces)
                guard let eventDate = SDate.fromYmd(cells[6].textOrEmpty.trimmingCharacters(in: .whitespaces)),
                      let onclick = try? cells[9].select("input").attr("onclick"),
                      let idString = onclick.firstMatch("/podglad/([0-9]+)'")?[1],
                      let id = Int64(idString) else { continue }
                let addedDate = SDate.fromYmd(cells[4].textOrEmpty.trimmingCharacters(in: .whitespaces))
                let lessons = (data.existing?.lessons ?? []) + data.lessons
                let startTime = lessons.first { $0.date == eventDate && $0.subjectId == subjectId }?.startTime
                let seen = profile.empty ? true : eventDate < today
                var event = Event(profileId: profileId, id: id, date: eventDate, time: startTime, topic: topic, color: nil,
                                  type: Event.typeHomework, teacherId: teacherId, subjectId: subjectId,
                                  teamId: data.teamClass?.id ?? -1, addedDate: addedDate?.millis ?? currentTimeMillis())
                event.isDownloaded = false
                data.events.append(event)
                data.metadata.append(Metadata(profileId: profileId, thingType: .homework, thingId: id, seen: seen, notified: seen))
            }
        }
        data.toRemove.append(.eventsFutureWithType(Event.typeHomework))
        data.setSyncNext(LibrusEndpoint.synergiaHomework, syncIn: 5 * LibrusConst.hour, forceFeature: .homework)
    }

    /// `LibrusSynergiaGetHomework` (`moje_zadania/podglad/{id}`) — treść i załączniki zadania.
    func parseSynergiaHomeworkDetails(_ html: String, event original: Event) throws -> Event {
        var event = original
        let doc = try SwiftSoup.parse(html)
        let rows = try doc.select("table.decorated tbody > tr").array()
        if let topic = try rows[safe: 1]?.select("td").array()[safe: 1]?.text() {
            event.topic = topic
        }
        if let bodyHtml = try rows[safe: 5]?.select("td").array()[safe: 1]?.html() {
            event.homeworkBody = bodyHtml.htmlToPlainText
        }
        event.isDownloaded = true
        event.attachmentIds = []
        event.attachmentNames = []
        if rows.count > 6 {
            for a in try rows[6].select("a").array() {
                guard let attachmentId = Int64(a.attrOrEmpty("href").components(separatedBy: "/").last ?? "") else { continue }
                event.addAttachment(id: attachmentId, name: a.textOrEmpty)
            }
        }
        return event
    }

    // MARK: Wiadomości (Synergia — zapasowo, gdy moduł wiadomości jest niedostępny)

    /// ID nauczyciela na podstawie „Nazwisko Imię” (tworzy nowego, jeśli brak).
    private func synergiaRecipientId(_ nameLastFirst: String) -> Int64 {
        if let t = data.teachers.values.singleOrNil(where: { $0.fullNameLastFirst == nameLastFirst }) { return t.id }
        let id = -LibrusUtil.crc16(LibrusUtil.swapFirstLast(nameLastFirst))
        let split = LibrusUtil.splitName(nameLastFirst)
        let teacher = Teacher(profileId: profileId, id: id, name: split?.1 ?? nameLastFirst, surname: split?.0 ?? "")
        data.teachers[id] = teacher
        return id
    }

    /// `LibrusSynergiaGetMessages` (`wiadomosci/5` lub `wiadomosci/6`)
    func parseSynergiaMessages(_ html: String, type: Int) throws {
        let doc = try SwiftSoup.parse(html)
        for row in try doc.select(".decorated.stretch tbody > tr").array() {
            guard let url = try row.select("a").first()?.attr("href"),
                  let idString = url.firstMatch("/wiadomosci/[0-9]+/[0-9]+/([0-9]+?)/")?[1],
                  let id = Int64(idString),
                  let senderCell = row.childOrNil(2),
                  let subjectCell = row.childOrNil(3),
                  let dateCell = row.childOrNil(4) else { continue }
            let subject = subjectCell.textOrEmpty
            let sentDate = LibrusUtil.isoMillis(dateCell.textOrEmpty)
            let recipientName = (senderCell.textOrEmpty.components(separatedBy: "(").first ?? "").fixName()
            let recipientId = synergiaRecipientId(recipientName)
            let read = senderCell.attrOrEmpty("style").trimmingCharacters(in: .whitespaces).isEmpty
            let notified = type == Message.typeSent ? true : (read || (profile?.empty ?? false))

            var message = Message(profileId: profileId, id: id, type: type, subject: subject, body: nil,
                                  senderId: type == Message.typeReceived ? recipientId : nil, addedDate: sentDate)
            message.hasAttachmentsFlag = !((try row.childOrNil(1)?.select("img").isEmpty()) ?? true)
            data.messages.append(message)
            data.messageRecipients.append(MessageRecipient(profileId: profileId,
                                                           id: type == Message.typeReceived ? -1 : recipientId,
                                                           replyId: -1, readDate: read ? 1 : 0, messageId: id))
            setSeenMetadata(.message, id, seen: notified, notified: notified)
        }
        setMessagesSyncNext(type)
    }

    func setMessagesSyncNext(_ type: Int) {
        if type == Message.typeReceived {
            data.setSyncNext(LibrusEndpoint.messagesReceived, syncIn: SYNC_ALWAYS)
        } else {
            data.setSyncNext(LibrusEndpoint.messagesSent, syncIn: LibrusConst.day, forceFeature: .messagesSent)
        }
    }

    static func synergiaSenderType(_ group: String?) -> (type: Int, description: String?) {
        switch group {
        case "Pomoc techniczna Librus", "SuperAdministrator": return (Teacher.typeSuperAdmin, nil)
        case "Administrator szkoły": return (Teacher.typeSchoolAdmin, nil)
        case "Dyrektor Szkoły": return (Teacher.typePrincipal, nil)
        case "Nauczyciel": return (Teacher.typeTeacher, nil)
        case "Rodzic", "Opiekun": return (Teacher.typeParent, nil)
        case "Sekretariat": return (Teacher.typeSecretariat, nil)
        case "Uczeń": return (Teacher.typeStudent, nil)
        case "Pedagog/Psycholog szkolny": return (Teacher.typePedagogue, nil)
        case "Pracownik biblioteki": return (Teacher.typeLibrarian, nil)
        case "Inny specjalista": return (Teacher.typeSpecialist, nil)
        case "Jednostka Nadrzędna": return (Teacher.typeOther, "Jednostka Nadrzędna")
        case "Jednostka Samorządu Terytorialnego": return (Teacher.typeOther, "Jednostka Samorządu Terytorialnego")
        default: return (Teacher.typeOther, nil)
        }
    }

    /// `LibrusSynergiaGetMessage` (`wiadomosci/1/{5|6}/{id}/f0`) — treść, załączniki, odbiorcy.
    func parseSynergiaMessage(_ html: String, message original: Message) throws -> Message {
        var message = original
        let doc = try SwiftSoup.parse(html)
        guard let messageElement = try doc.select(".container-message tr").first()?.childOrNil(1) else {
            throw ApiError(.invalidResponse, message: "Nie udało się odczytać wiadomości.", tag: "LibrusSynergiaGetMessage")
        }
        let elements = messageElement.children().array()
        let detailsElement = elements[safe: 1]
        let readElement = elements.last
        message.body = try messageElement.select(".container-message-content").html()
        message.clearAttachments()
        if elements.count >= 5 {
            for (i, row) in try elements[3].select("tr").array().enumerated() where i > 0 {
                let filename = row.childOrNil(0)?.textOrEmpty.trimmingCharacters(in: .whitespaces) ?? ""
                let onclick = (try? row.select("img").attr("onclick")) ?? ""
                guard let idString = onclick.firstMatch("wiadomosci\\\\/pobierz_zalacznik\\\\/[0-9]+?\\\\/([0-9]+)\"")?[1],
                      let attachmentId = Int64(idString) else { continue }
                message.addAttachment(id: attachmentId, name: filename, size: -1)
            }
        }

        var recipients: [MessageRecipient] = []
        if message.type == Message.typeSent {
            for (i, receiver) in ((try readElement?.select("tr").array()) ?? []).enumerated() where i > 0 {
                let fullName = receiver.childOrNil(0)?.textOrEmpty ?? ""
                let receiverName = LibrusUtil.swapFirstLast(fullName.components(separatedBy: "(").first ?? "")
                let receiverId = data.teachers.values.singleOrNil { $0.fullName == receiverName }?.id ?? -1
                let readText = receiver.childOrNil(1)?.textOrEmpty.trimmingCharacters(in: .whitespaces) ?? ""
                let readDate: Int64 = readText == "NIE" ? 0 : LibrusUtil.isoMillis(readText)
                recipients.append(MessageRecipient(profileId: profileId, id: receiverId, readDate: readDate, messageId: message.id))
            }
        } else {
            let senderFullName = (try? detailsElement?.childOrNil(0)?.select(".left").text()) ?? ""
            let group = senderFullName.firstMatch("\\[(.+?)]")?[1].trimmingCharacters(in: .whitespaces)
            if let senderId = message.senderId, var teacher = data.teachers[senderId] {
                let (type, description) = LibrusContext.synergiaSenderType(group)
                teacher.setTeacherType(type)
                if let description { teacher.typeDescription = description }
                data.teachers[senderId] = teacher
            }
            let readText = (try? readElement?.select(".left").text()) ?? ""
            let readDate: Int64 = readText.isEmpty ? 0 : LibrusUtil.isoMillis(readText)
            recipients.append(MessageRecipient(profileId: profileId, id: -1, readDate: readDate, messageId: message.id))
        }

        if !(data.existing?.isSeen(.message, message.id) ?? false) {
            setSeenMetadata(.message, message.id, seen: true, notified: true)
        }
        data.messageRecipients += recipients
        data.messages.append(message)
        data.messageListReplace = true
        return message
    }
}

// MARK: - Operacje Synergii (z siecią)

extension LibrusContext {
    func syncSynergiaInfo() async throws {
        try parseSynergiaInfo(try await synergiaGet("informacja", tag: "LibrusSynergiaInfo"))
    }

    func syncSynergiaHomework() async throws {
        guard profile != nil else { return }
        let html = try await synergiaGet("moje_zadania", method: "POST", parameters: synergiaHomeworkParameters(),
                                         tag: "LibrusSynergiaHomework")
        try parseSynergiaHomework(html)
    }

    func syncSynergiaMessages(type: Int) async throws {
        let endpoint = type == Message.typeSent ? "wiadomosci/6" : "wiadomosci/5"
        try parseSynergiaMessages(try await synergiaGet(endpoint, tag: "LibrusSynergiaGetMessages"), type: type)
    }

    func synergiaGetHomework(_ event: Event) async throws {
        let html = try await synergiaGet("moje_zadania/podglad/\(event.id)", tag: "LibrusSynergiaGetHomework")
        let updated = try parseSynergiaHomeworkDetails(html, event: event)
        data.events.append(updated)
        data.eventListReplace = true
        data.result = .object(["eventId": .int(updated.id)])
    }

    func synergiaGetMessage(_ message: Message) async throws {
        guard profile != nil else { return }
        let box = message.type == Message.typeSent ? 6 : 5
        let html = try await synergiaGet("wiadomosci/1/\(box)/\(message.id)/f0", tag: "LibrusSynergiaGetMessage")
        let updated = try parseSynergiaMessage(html, message: message)
        data.result = .object(["messageId": .int(updated.id)])
    }

    /// `LibrusSynergiaMarkAllAnnouncementsAsRead` (`ogloszenia`)
    func synergiaMarkAllAnnouncementsAsRead() async throws {
        _ = try await synergiaGet("ogloszenia", tag: "LibrusSynergiaMarkAllAnnouncementsAsRead")
        let ids = Set((data.existing?.announcements ?? []).map(\.id) + data.announcements.map(\.id))
        for id in ids.sorted() {
            setSeenMetadata(.announcement, id, seen: true, notified: true)
        }
    }

    /// `LibrusSynergiaGetAttachment` — załącznik wiadomości przez Synergię.
    func synergiaGetMessageAttachment(messageId: Int64, attachmentId: Int64, name: String) async throws {
        let url = try await redirectUrlGet("\(LibrusConst.synergiaMessagesAttachmentURL)/\(messageId)/\(attachmentId)",
                                           tag: "LibrusSynergiaGetAttachment")
        try await sandboxDownloadAttachment(url, name: name)
    }

    /// `LibrusSynergiaHomeworkGetAttachment` — załącznik zadania domowego.
    func synergiaGetHomeworkAttachment(attachmentId: Int64, name: String) async throws {
        let url = try await redirectUrlGet("\(LibrusConst.synergiaHomeworkAttachmentURL)/\(attachmentId)",
                                           tag: "LibrusSynergiaHomeworkGetAttachment")
        try await sandboxDownloadAttachment(url, name: name)
    }
}
