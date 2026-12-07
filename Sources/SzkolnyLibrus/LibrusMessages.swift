//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Moduł wiadomości Librusa (`wiadomosci.librus.pl/module`): lista, treść, odbiorcy, wysyłanie, załączniki (sandbox).
//

import Foundation
import SzkolnyKit

extension LibrusContext {
    // MARK: Lista wiadomości

    /// `LibrusMessagesGetList` (`Inbox/action/GetList`, `Outbox/action/GetList`)
    func parseMessagesList(_ doc: LibrusXMLElement, type: Int) {
        let received = type == Message.typeReceived
        let items = doc.first("GetList data")?.children ?? []
        for element in items {
            guard let id = Int64(element.selectText("messageId").trimmingCharacters(in: .whitespaces)) else { continue }
            let subject = element.selectText("topic").trimmingCharacters(in: .whitespaces)
            let readDateText = element.selectText("readDate").trimmingCharacters(in: .whitespaces)
            let readDate: Int64 = readDateText.isEmpty ? 0 : LibrusUtil.isoMillis(readDateText)
            let sentDate = LibrusUtil.isoMillis(element.selectText("sendDate").trimmingCharacters(in: .whitespaces))
            let firstName = element.selectText(received ? "senderFirstName" : "receiverFirstName").fixName()
            let lastName = element.selectText(received ? "senderLastName" : "receiverLastName").fixName()

            let recipientId: Int64
            if let t = data.teachers.values.singleOrNil(where: { $0.name == firstName && $0.surname == lastName }) {
                recipientId = t.id
            } else {
                recipientId = -LibrusUtil.crc16("\(firstName) \(lastName)")
                data.teachers[recipientId] = Teacher(profileId: profileId, id: recipientId, name: firstName, surname: lastName)
            }
            let notified = received ? (readDate > 0 || (profile?.empty ?? false)) : true

            var message = Message(profileId: profileId, id: id, type: type, subject: subject, body: nil,
                                  senderId: received ? recipientId : nil, addedDate: sentDate)
            if element.selectText("isAnyFileAttached") == "1" { message.hasAttachmentsFlag = true }
            data.messages.append(message)
            data.messageRecipients.append(MessageRecipient(profileId: profileId, id: received ? -1 : recipientId,
                                                           replyId: -1, readDate: readDate, messageId: id))
            setSeenMetadata(.message, id, seen: notified, notified: notified)
        }
        setMessagesSyncNext(type)
    }

    func messagesGetList(type: Int) async throws {
        let module = type == Message.typeSent ? "Outbox/action/GetList" : "Inbox/action/GetList"
        let doc = try await messagesGet(module, parameters: [("archive", "0")], tag: "LibrusMessagesGetList")
        parseMessagesList(doc, type: type)
    }

    // MARK: Treść wiadomości

    /// Typ nadawcy na podstawie `senderGroupId` (https://api.librus.pl/2.0/Messages/Role).
    static func messagesSenderType(_ groupId: Int?) -> (type: Int, description: String?, usesUserClass: Bool) {
        switch groupId {
        case 0, 1, 99: return (Teacher.typeSuperAdmin, nil, false)
        case 2: return (Teacher.typeSchoolAdmin, nil, false)
        case 3: return (Teacher.typePrincipal, nil, false)
        case 4: return (Teacher.typeTeacher, nil, false)
        case 5, 9: return (Teacher.typeParent, nil, true)
        case 7: return (Teacher.typeSecretariat, nil, false)
        case 8: return (Teacher.typeStudent, nil, true)
        case 10: return (Teacher.typePedagogue, nil, false)
        case 11: return (Teacher.typeLibrarian, nil, false)
        case 12: return (Teacher.typeSpecialist, nil, false)
        case 21: return (Teacher.typeOther, "Jednostka Nadrzędna", false)
        case 50: return (Teacher.typeOther, "Jednostka Samorządu Terytorialnego", false)
        default: return (Teacher.typeOther, nil, false)
        }
    }

    /// Dekoduje treść wiadomości (Base64 → HTML z `<br>`).
    static func decodeMessageBody(_ base64: String) -> String {
        let cleaned = base64.components(separatedBy: .whitespacesAndNewlines).joined()
        var padded = cleaned
        while padded.count % 4 != 0 { padded += "=" }
        let decoded = Data(base64Encoded: padded).flatMap { String(data: $0, encoding: .utf8) ?? String(data: $0, encoding: .isoLatin1) } ?? ""
        return decoded.replacingOccurrences(of: "\n", with: "<br>")
            .replacingOccurrences(of: "<![CDATA[", with: "")
            .replacingOccurrences(of: "]]>", with: "")
    }

    /// `LibrusMessagesGetMessage` (`GetMessage`)
    func parseMessage(_ doc: LibrusXMLElement, message original: Message) -> Message? {
        guard let element = doc.first("response GetMessage data") else { return nil }
        var message = original
        message.body = LibrusContext.decodeMessageBody(element.selectText("Message"))
        message.clearAttachments()
        for item in element.select("attachments ArrayItem") {
            guard let id = Int64(item.selectText("id").trimmingCharacters(in: .whitespaces)) else { continue }
            message.addAttachment(id: id, name: item.selectText("filename"), size: -1)
        }

        var recipients: [MessageRecipient] = []
        if message.type == Message.typeReceived {
            let senderLoginId = element.selectText("senderId").notEmptyOrNil
            let senderGroupId = Int(element.selectText("senderGroupId"))
            let userClass = element.selectText("userClass").notEmptyOrNil
            if let senderId = message.senderId, var teacher = data.teachers[senderId] {
                teacher.loginId = senderLoginId
                let (type, description, usesUserClass) = LibrusContext.messagesSenderType(senderGroupId)
                if usesUserClass {
                    if teacher.typeDescription == nil { teacher.typeDescription = userClass }
                } else if let description {
                    teacher.typeDescription = description
                }
                teacher.setTeacherType(type)
                data.teachers[senderId] = teacher
            }
            let readDateText = element.selectText("readDate")
            let readDate: Int64 = readDateText.isEmpty ? 0 : LibrusUtil.isoMillis(readDateText)
            recipients.append(MessageRecipient(profileId: profileId, id: -1, readDate: readDate, messageId: message.id))
        } else if message.type == Message.typeSent {
            for receiver in element.select("receivers ArrayItem") {
                let firstName = receiver.selectText("firstName").fixName()
                let lastName = receiver.selectText("lastName").fixName()
                let loginId = receiver.selectText("receiverId")
                var receiverId: Int64 = -1
                if var teacher = data.teachers.values.singleOrNil(where: { $0.name == firstName && $0.surname == lastName }) {
                    receiverId = teacher.id
                    teacher.loginId = loginId
                    data.teachers[teacher.id] = teacher
                }
                let readText = receiver.selectText("readed")
                let readDate: Int64 = readText.isEmpty ? 0 : LibrusUtil.isoMillis(readText)
                recipients.append(MessageRecipient(profileId: profileId, id: receiverId, readDate: readDate, messageId: message.id))
            }
        }

        if !(data.existing?.isSeen(.message, message.id) ?? false) {
            setSeenMetadata(.message, message.id, seen: true, notified: true)
        }
        data.messageRecipients += recipients
        data.messages.append(message)
        data.messageListReplace = true
        return message
    }

    func messagesGetMessage(_ message: Message) async throws {
        guard profile != nil else { return }
        let doc = try await messagesGet("GetMessage", parameters: [("messageId", String(message.id)), ("archive", "0")],
                                        tag: "LibrusMessagesGetMessage")
        if let updated = parseMessage(doc, message: message) {
            data.result = .object(["messageId": .int(updated.id)])
        }
    }

    // MARK: Odbiorcy

    /// Typy list odbiorców (`Receivers/action/GetTypes`).
    static func parseRecipientTypes(_ doc: LibrusXMLElement) -> [(id: String, name: String)] {
        doc.select("response GetTypes data list ArrayItem").compactMap { item in
            guard let id = item.descendants(named: "id", includeSelf: false).first?.ownText,
                  let name = item.descendants(named: "name", includeSelf: false).first?.ownText else { return nil }
            return (id.trimmingCharacters(in: .whitespacesAndNewlines), name.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Odbiorcy jednego typu (`Receivers/action/GetListForType`, po konwersji XML → JSON).
    func parseRecipientList(_ json: JSON, typeId: String, typeName: String) {
        guard let dataEl = json.getJsonObject("response")?.getJsonObject("GetListForType")?.getJsonObject("data") else { return }
        if let list = dataEl["ArrayItem"]?.arrayValue {
            for item in list where item.isObject { processRecipientElement(item, typeId: typeId, typeName: typeName, listName: nil) }
        } else if let item = dataEl.getJsonObject("ArrayItem") {
            processRecipientElement(item, typeId: typeId, typeName: typeName, listName: nil)
        }
    }

    private func processRecipientElement(_ element: JSON, typeId: String, typeName: String, listName: String?) {
        let listEl = element.getJsonObject("list")?["ArrayItem"]
        if let list = listEl?.arrayValue {
            let label = element.getString("label") ?? ""
            for item in list where item.isObject { processRecipientElement(item, typeId: typeId, typeName: typeName, listName: label) }
            return
        }
        if let item = listEl, item.isObject {
            processRecipientElement(item, typeId: typeId, typeName: typeName, listName: element.getString("label") ?? "")
            return
        }
        processRecipient(element, typeId: typeId, typeName: typeName, listName: listName)
    }

    private func processRecipient(_ recipient: JSON, typeId: String, typeName: String, listName: String?) {
        guard let id = recipient.getLong("id"), let label = recipient.getString("label") else { return }
        var fullNameLastFirst = label.fixName()
        var description: String?
        if typeId == "parentsCouncil" || typeId == "schoolParentsCouncil", let r = label.range(of: " - ", options: .backwards) {
            fullNameLastFirst = String(label[..<r.lowerBound]).fixName()
            description = String(label[r.upperBound...])
        }
        let council = [listName, description].compactMap { $0 }.joined(separator: ": ")
        var typeDescription: String?
        let type: Int
        switch typeId {
        case "tutors": type = Teacher.typeEducator
        case "teachers": type = Teacher.typeTeacher
        case "classParents", "guardians": type = Teacher.typeParent
        case "parentsCouncil":
            typeDescription = council
            type = Teacher.typeParentsCouncil
        case "schoolParentsCouncil":
            typeDescription = council
            type = Teacher.typeSchoolParentsCouncil
        case "pedagogue": type = Teacher.typePedagogue
        case "librarian": type = Teacher.typeLibrarian
        case "admin": type = Teacher.typeSchoolAdmin
        case "secretary": type = Teacher.typeSecretariat
        case "sadmin": type = Teacher.typeSuperAdmin
        default:
            typeDescription = typeName
            type = Teacher.typeOther
        }

        var teacher: Teacher
        if let existing = data.teachers.values.singleOrNil(where: {
            $0.fullNameLastFirst == fullNameLastFirst
                && ((type != Teacher.typeSchoolAdmin && type != Teacher.typePedagogue) || $0.isType(type))
        }) {
            teacher = existing
        } else {
            teacher = Teacher(profileId: profileId, id: id, name: fullNameLastFirst, surname: nil)
            if typeId == "sadmin" && id == 2 {
                teacher.name = "Pomoc"
                teacher.surname = "Techniczna LIBRUS"
            } else if let split = LibrusUtil.splitName(fullNameLastFirst) {
                teacher.name = split.1
                teacher.surname = split.0
            }
        }
        teacher.loginId = String(id)
        teacher.setTeacherType(type)
        if (teacher.typeDescription ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
            teacher.typeDescription = typeDescription
        }
        data.teachers[teacher.id] = teacher
    }

    func messagesGetRecipientList() async throws {
        let tag = "LibrusMessagesGetRecipientList"
        let typesDoc = try await messagesGet("Receivers/action/GetTypes", parameters: [("includeClass", "1")], tag: tag)
        for type in LibrusContext.parseRecipientTypes(typesDoc) where type.id != "contactsGroups" {
            try data.checkCancelled()
            let json = try await messagesGetJson("Receivers/action/GetListForType", parameters: [("receiverType", type.id)], tag: tag)
            parseRecipientList(json, typeId: type.id, typeName: type.name)
        }
        data.profile?.lastReceiversSync = currentTimeMillis()
    }

    // MARK: Wysyłanie

    static func sendMessageParameters(recipients: [Teacher], subject: String, text: String) -> [(String, String)] {
        [
            ("topic", LibrusUtil.base64(subject)),
            ("message", LibrusUtil.base64(text)),
            ("receivers", recipients.compactMap(\.loginId).joined(separator: ",")),
            ("actions", LibrusUtil.base64("<Actions/>")),
        ]
    }

    /// Identyfikator wysłanej wiadomości z odpowiedzi `SendMessage`.
    static func parseSendMessageResponse(_ json: JSON) throws -> Int64 {
        let response = json.getJsonObject("response")?.getJsonObject("SendMessage")
        guard response?.getString("status") == "ok", let id = response?.getLong("data") else {
            throw ApiError(.messageSendFailed, message: response?.getString("message"), response: json.serializedString(),
                           tag: "LibrusMessagesSendMessage")
        }
        return id
    }

    func messagesSendMessage(recipients: [Teacher], subject: String, text: String) async throws {
        let tag = "LibrusMessagesSendMessage"
        guard recipients.contains(where: { $0.loginId != nil }) else {
            throw ApiError(.messageSendFailed, message: "Brak odbiorców, do których można wysłać wiadomość.", tag: tag)
        }
        let json = try await messagesGetJson("SendMessage",
                                             parameters: LibrusContext.sendMessageParameters(recipients: recipients,
                                                                                            subject: subject, text: text),
                                             tag: tag)
        let id = try LibrusContext.parseSendMessageResponse(json)
        try await messagesGetList(type: Message.typeSent)
        let message = data.messages.first { $0.isSent && $0.id == id }
        var result: [String: JSON] = ["messageId": .int(id)]
        if let date = message?.addedDate { result["sentDate"] = .int(date) }
        data.result = .object(result)
    }

    // MARK: Załączniki

    /// `LibrusMessagesGetAttachment` (`GetFileDownloadLink`)
    func messagesGetAttachment(messageId: Int64, attachmentId: Int64, name: String) async throws {
        let doc = try await messagesGet("GetFileDownloadLink",
                                        parameters: [("fileId", String(attachmentId)), ("msgId", String(messageId)), ("archive", "0")],
                                        tag: "LibrusMessagesGetAttachment")
        let link = doc.selectText("response GetFileDownloadLink downloadLink")
        try await sandboxDownloadAttachment(link, name: name)
    }

    enum SandboxLink: Equatable {
        case failed
        case key(String)
        case direct(String)
    }

    static func parseSandboxLink(_ link: String) -> SandboxLink {
        if link.contains("CSDownloadFailed") { return .failed }
        if let key = link.firstMatch("singleUseKey=([0-9A-z_]+)")?[1] { return .key(key) }
        return .direct("\(link)/get")
    }

    /// `LibrusSandboxDownloadAttachment`
    func sandboxDownloadAttachment(_ link: String, name: String) async throws {
        let tag = "LibrusSandboxDownloadAttachment"
        let request: HTTPRequest
        switch LibrusContext.parseSandboxLink(link) {
        case .failed:
            throw LibrusErrors.error(.librusMessagesAttachmentNotFound, tag: tag, response: link)
        case .key(let key):
            var tries = 0
            while true {
                try data.checkCancelled()
                let json = try await sandboxGet("CSCheckKey", parameters: [("singleUseKey", key)], tag: tag)
                let status = json.getString("status")
                if status == "ready" { break }
                guard status == "not_downloaded_yet" else {
                    throw ApiError(.invalidResponse, message: "Nieprawidłowa odpowiedź serwera załączników.",
                                   response: json.serializedString(), tag: tag)
                }
                tries += 1
                if tries > 6 {
                    throw ApiError(.fileDownload, message: "Załącznik nie jest jeszcze gotowy do pobrania. Spróbuj ponownie później.",
                                   response: json.serializedString(), tag: tag)
                }
                try await Task.sleep(nanoseconds: 2_000_000_000)
            }
            request = try .postForm("\(LibrusConst.sandboxURL)CSDownload&singleUseKey=\(key)", form: [],
                                    headers: ["User-Agent": LibrusConst.synergiaUserAgent])
        case .direct(let url):
            request = try .get(url, headers: ["User-Agent": LibrusConst.synergiaUserAgent])
        }
        data.downloadedFile = try await data.http.download(request, fileName: name)
    }
}
