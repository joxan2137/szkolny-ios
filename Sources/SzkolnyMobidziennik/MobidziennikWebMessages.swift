//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Mobidziennik — wiadomości ze strony WWW: odebrane, wysłane, wyszukiwarka (wszystkie), treść wiadomości,
// wysyłanie i lista odbiorców (`data/web/MobidziennikWebMessages*.kt`, `…GetMessage`, `…SendMessage`,
// `…GetRecipientList`).
//

import Foundation
import SzkolnyKit

extension MobidziennikData {

    // MARK: - Odebrane (`/dziennik/wiadomosci`)

    func syncMessagesInbox() async throws {
        let text = try await webGet(MobidziennikEndpoint.tag(MobidziennikEndpoint.webMessagesInbox), "/dziennik/wiadomosci")
        try parseMessagesInbox(text)
        data.setSyncNext(MobidziennikEndpoint.webMessagesInbox, syncIn: SYNC_ALWAYS)
    }

    func parseMessagesInbox(_ text: String, today: SDate = .today) throws {
        if text.contains("Brak wiadomości odebranych.") { return }
        let doc = HTMLDocument.parse(text)

        var currentYear = today.year
        var currentMonth = today.month

        guard let list = doc.getElementsByClass("spis").first?.getElementsByClass("podswietl") else { return }
        for item in list {
            guard let id = Int64(item.attr("rel")) else { continue }

            let subjectEl = item.selectFirst("td:eq(0)")
            let hasAttachments = !(subjectEl?.getElementsByTag("a").isEmpty ?? true)
            let subject = subjectEl?.ownText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            let addedDateText = item.selectFirst("td:eq(4)")?.text.trimmingCharacters(in: .whitespaces) ?? ""
            var (date, time) = MobiParse.parseDateTime(addedDateText, today: today)
            // wiadomości są posortowane od najnowszej — rok wyznaczamy cofając się w czasie
            if date.month > currentMonth { currentYear -= 1 }
            currentMonth = date.month
            date.year = currentYear

            let senderName = item.selectFirst("td:eq(3)")?.ownText ?? ""
            let senderId = teacherId(lastFirst: senderName)
            data.messageRecipientsIgnore.append(MessageRecipient(profileId: profileId, id: -1, messageId: id))

            let isRead = item.selectFirst("td:eq(5) span")?.hasClass("wiadomosc_przeczytana") == true

            var message = Message(profileId: profileId, id: id, type: Message.typeReceived, subject: subject, body: nil,
                                  senderId: senderId, addedDate: date.combine(with: time))
            if hasAttachments { message.hasAttachmentsFlag = true }
            data.messages.append(message)
            // nowe — z powiadomieniem (jeśli nieprzeczytane); istniejące — aktualizacja stanu przeczytania
            data.addMetadata(.message, id, seen: isRead, notified: isRead || profileEmpty)
            data.setSeenMetadata.append(Metadata(profileId: profileId, thingType: .message, thingId: id,
                                                 seen: isRead, notified: isRead || profileEmpty))
        }
    }

    // MARK: - Wysłane (`/dziennik/wiadomosciwyslane`)

    func syncMessagesSent() async throws {
        let text = try await webGet(MobidziennikEndpoint.tag(MobidziennikEndpoint.webMessagesSent), "/dziennik/wiadomosciwyslane")
        try parseMessagesSent(text)
        data.setSyncNext(MobidziennikEndpoint.webMessagesSent, syncIn: MobidziennikConst.day, forceFeature: .messagesSent)
    }

    func parseMessagesSent(_ text: String, today: SDate = .today) throws {
        if text.contains("Brak wiadomości wysłanych.") { return }
        let doc = HTMLDocument.parse(text)

        var currentYear = today.year
        var currentMonth = today.month

        guard let list = doc.getElementsByClass("spis").first?.getElementsByClass("podswietl") else { return }
        for item in list {
            guard let id = Int64(item.attr("rel")) else { continue }

            let subject = item.selectFirst("td:eq(0)")?.ownText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let hasAttachments = !(item.selectFirst("td:eq(1)")?.getElementsByTag("a").isEmpty ?? true)

            let readByString = item.selectFirst("td:eq(4)")?.text ?? ""
            let readByMatch = readByString.firstMatch(MobiRegex.messageSentReadBy)
            let readBy = Int(readByMatch?[1] ?? "") ?? 0
            let sentTo = Int(readByMatch?[2] ?? "") ?? 0
            let readState: Int64 = readBy == 0 ? 0 : (readBy == sentTo ? 1 : -1)

            if let recipientEl = item.selectFirst("td:eq(2) a span") {
                for recipientName in recipientEl.ownText.components(separatedBy: ", ") {
                    let recipientId = teacherId(lastFirst: recipientName) ?? -1
                    data.messageRecipientsIgnore.append(MessageRecipient(profileId: profileId, id: recipientId, replyId: -1,
                                                                         readDate: readState, messageId: id))
                }
            }

            let addedDateText = item.selectFirst("td:eq(3)")?.text.trimmingCharacters(in: .whitespaces) ?? ""
            var (date, time) = MobiParse.parseDateTime(addedDateText, today: today)
            if date.month > currentMonth { currentYear -= 1 }
            currentMonth = date.month
            date.year = currentYear

            var message = Message(profileId: profileId, id: id, type: Message.typeSent, subject: subject, body: nil,
                                  senderId: nil, addedDate: date.combine(with: time))
            if hasAttachments { message.hasAttachmentsFlag = true }
            data.messages.append(message)
            data.setSeenMetadata.append(Metadata(profileId: profileId, thingType: .message, thingId: id, seen: true, notified: true))
        }
    }

    // MARK: - Wyszukiwarka wiadomości (`/dziennik/wyszukiwarkawiadomosci`)

    func syncMessagesAll() async throws {
        let query = data.profile?.studentNameLong.notEmptyOrNil ?? "a"
        let text = try await webGet(MobidziennikEndpoint.tag(MobidziennikEndpoint.webMessagesAll),
                                    "/dziennik/wyszukiwarkawiadomosci", parameters: [("q", query)])
        try parseMessagesAll(text)
        // co 7 dni — w tygodniu raczej nie przybędzie więcej niż 30 wiadomości bez normalnej synchronizacji
        data.setSyncNext(MobidziennikEndpoint.webMessagesAll, syncIn: 7 * MobidziennikConst.day)
    }

    func parseMessagesAll(_ text: String) throws {
        let doc = HTMLDocument.parse(text)
        guard let listElement = doc.getElementsByClass("spis").first else { return }
        for item in listElement.getElementsByClass("podswietl") {
            guard let id = Int64(item.attr("rel").replacingRegex(MobiRegex.notDigits, with: "")) else { continue }

            let subject = item.selectFirst("td:eq(0) div")?.text ?? ""
            let addedDate = MobiParse.isoHmMillis(item.selectFirst("td:eq(1)")?.text)

            var type = Message.typeReceived
            if let typeEl = item.selectFirst("td:eq(2) img"), typeEl.outerHtml.contains("mail_send.png") {
                type = Message.typeSent
            }

            let senderText = item.selectFirst("td:eq(3) div")?.text ?? ""
            var senderId: Int64?
            if type == Message.typeReceived {
                senderId = teacherId(lastFirst: senderText)
                data.messageRecipientsIgnore.append(MessageRecipient(profileId: profileId, id: -1, messageId: id))
            } else {
                for recipientName in senderText.components(separatedBy: ", ") {
                    let recipientId = teacherId(lastFirst: recipientName) ?? -1
                    data.messageRecipientsIgnore.append(MessageRecipient(profileId: profileId, id: recipientId, messageId: id))
                }
            }

            let message = Message(profileId: profileId, id: id, type: type, subject: subject, body: nil,
                                  senderId: senderId, addedDate: addedDate)
            data.messages.append(message)
            data.addMetadata(.message, id, seen: true, notified: true)
        }
    }

    // MARK: - Treść wiadomości

    func getMessage(_ message: Message) async throws {
        let typeUrl = message.isSent ? "wiadwyslana" : "wiadodebrana"
        let text = try await webGet("MobidziennikWebGetMessage", "/dziennik/\(typeUrl)/?id=\(message.id)")
        try parseMessage(text, message: message)
    }

    func parseMessage(_ text: String, message original: Message) throws {
        var message = original
        let doc = HTMLDocument.parse(text)
        guard let content = doc.selectFirst("#content") else {
            throw ApiError(.messageNotFound, message: "Nie znaleziono wiadomości.", response: text, tag: "MobidziennikWebGetMessage")
        }
        let body = content.selectFirst(".wiadomosc_tresc")
        // białe znaki zwinięte jak w sformatowanym HTML z Jsoup (Android) — dla wyrażeń regularnych
        let bodyHtml = body?.html.fixWhiteSpaces() ?? ""
        var recipients: [MessageRecipient] = []

        if !message.isSent {
            var readDate = currentTimeMillis()
            if let m = bodyHtml.firstMatch(MobiRegex.messageReadDate) {
                readDate = Self.readDateMillis(m)
            }
            recipients.append(MessageRecipient(profileId: profileId, id: -1, readDate: readDate, messageId: message.id))
        } else {
            message.senderId = nil
            for recipientEl in content.select("table.spis tr:has(td)") {
                guard let senderEl = recipientEl.selectFirst("td:eq(1)") else { continue }
                let receiverId = teacherId(lastFirst: senderEl.text) ?? -1

                var readDate: Int64 = 0
                guard let isReadEl = recipientEl.selectFirst("td:eq(4)") else { continue }
                if isReadEl.html.contains("tak") {
                    guard let readDateEl = recipientEl.selectFirst("td:eq(5) small") else { continue }
                    if let m = readDateEl.ownText.firstMatch(MobiRegex.messageSentReadDate) {
                        readDate = Self.readDateMillis(m)
                    }
                }
                recipients.append(MessageRecipient(profileId: profileId, id: receiverId, readDate: readDate, messageId: message.id))
            }
        }

        // usuwa nadawcę i datę przeczytania z treści
        body?.select("div").remove()
        message.body = body?.html ?? ""

        message.clearAttachments()
        for match in text.allMatches(MobiRegex.webAttachment) {
            guard let attachmentId = Int64(match[2]) else { continue }
            var size = Float(match[4]) ?? -1
            switch match[5] {
            case "K": size *= 1024
            case "M": size *= 1024 * 1024
            case "G": size *= 1024 * 1024 * 1024
            default: break
            }
            message.addAttachment(id: attachmentId, name: match[3].htmlDecoded, size: Int64(size))
        }

        data.setSeenMetadata.append(Metadata(profileId: profileId, thingType: .message, thingId: message.id, seen: true, notified: true))
        data.messageRecipients.append(contentsOf: recipients)
        data.messages.append(message)
        data.messageListReplace = true
        data.result = .object(["messageId": .int(message.id)])
    }

    /// Grupy: 1 — dzień, 2 — miesiąc (słownie), 3 — rok, 4 — godzina.
    private static func readDateMillis(_ m: [String]) -> Int64 {
        let date = SDate(Int(m[3]) ?? 2019, MobiParse.monthFromName(m[2]), Int(m[1]) ?? 1)
        return date.combine(with: STime.fromHms(m[4]) ?? STime(0, 0))
    }

    // MARK: - Wysyłanie

    func sendMessage(recipients: [Teacher], subject: String, text: String) async throws {
        var params: [(String, String)] = [("nazwa", subject), ("tresc", text)]
        for teacher in recipients {
            if let loginId = teacher.loginId { params.append(("odbiorcy[]", loginId)) }
        }
        let response = try await webGet("MobidziennikWebSendMessage", "/dziennik/dodajwiadomosc", method: "POST", parameters: params)
        guard response.contains(">Wiadomość została wysłana.<") else {
            throw ApiError(.messageSendFailed, message: "Nie udało się wysłać wiadomości.", response: response,
                           tag: "MobidziennikWebSendMessage")
        }
        // pobierz wysłaną wiadomość
        try await syncMessagesAll()
        if let sent = data.messages.first(where: { $0.isSent && $0.subject == subject }) {
            data.result = .object(["messageId": .int(sent.id), "addedDate": .int(sent.addedDate)])
        }
    }

    // MARK: - Lista odbiorców (`/mobile/dodajwiadomosc`)

    func getRecipientList() async throws {
        let text = try await webGet("MobidziennikWebGetRecipientList", "/mobile/dodajwiadomosc")
        try parseRecipientList(text)
        data.profile?.lastReceiversSync = currentTimeMillis()
    }

    func parseRecipientList(_ text: String) throws {
        guard let match = text.firstMatch(MobiRegex.messageRecipientsJson) else { return }
        guard let lists = try JSON.parse(match[1]).arrayValue else { return }
        for list in lists {
            let listType = Int(list.getString("typ") ?? "") ?? -1
            let listName = list.getString("nazwa") ?? ""
            for recipient in list.getJsonArray("dane") ?? [] {
                if recipient.getBoolean("lista") == true {
                    for r in recipient.getJsonArray("dane") ?? [] {
                        processRecipient(listType: listType, listName: recipient.getString("nazwa") ?? "", recipient: r)
                    }
                } else {
                    processRecipient(listType: listType, listName: listName, recipient: recipient)
                }
            }
        }
    }

    private func processRecipient(listType: Int, listName: String, recipient: JSON) {
        guard let id = recipient.getString("id"),
              let idLong = Int64(id.replacingRegex(MobiRegex.notDigits, with: "")) else { return }
        var teacher = data.teachers[idLong] ?? {
            var t = Teacher(profileId: profileId, id: idLong, name: "", surname: nil)
            if let fullName = recipient.getString("nazwa")?.fixName() {
                t.name = fullName
                // „Nazwisko Imię”
                let parts = fullName.components(separatedBy: " ")
                if parts.count >= 2 {
                    t.name = parts[1]
                    t.surname = parts[0]
                }
            }
            return t
        }()
        teacher.loginId = id
        switch listType {
        case 1: teacher.setTeacherType(Teacher.typePrincipal)
        case 2: teacher.setTeacherType(Teacher.typeTeacher)
        case 3: teacher.setTeacherType(Teacher.typeParent)
        case 4: teacher.setTeacherType(Teacher.typeStudent)
        // 5 — użytkownicy zewnętrzni, 6 — samorządy klasowe
        case 7: teacher.setTeacherType(Teacher.typeParentsCouncil) // rady oddziałowe rodziców
        case 8:
            teacher.setTeacherType(Teacher.typeEducator)
            teacher.typeDescription = listName
        case 9: teacher.setTeacherType(Teacher.typePedagogue)
        case 10: teacher.setTeacherType(Teacher.typeSpecialist)
        default:
            switch listName {
            case "Administratorzy": teacher.setTeacherType(Teacher.typeSchoolAdmin)
            case "Sekretarka": teacher.setTeacherType(Teacher.typeSecretariat)
            case "Wsparcie techniczne mobiDziennik": teacher.setTeacherType(Teacher.typeSuperAdmin)
            default:
                teacher.setTeacherType(Teacher.typeOther)
                teacher.typeDescription = listName
            }
        }
        data.teachers[idLong] = teacher
    }
}
