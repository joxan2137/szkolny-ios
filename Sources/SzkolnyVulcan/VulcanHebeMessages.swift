//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiedniki `data/hebe/VulcanHebeMessages.kt`, `VulcanHebeMessagesChangeStatus.kt`
// i `VulcanHebeSendMessage.kt`.
//
// Android dopisuje identyfikatory wiadomości (`uuid`, `globalKey`, `threadKey`) na początku treści
// (`[META:…]`). Tu treść pozostaje czysta, a identyfikatory trafiają do pamięci podręcznej modułu
// (`data.cache["messageMeta"]`); znacznik `[META:…]` w treści jest nadal rozpoznawany przy odczycie.
//

import Foundation
import SzkolnyKit

extension VulcanHebe {
    static let messageMetaKey = "messageMeta"

    // MARK: Metadane wiadomości

    func messageMeta(_ messageId: Int64, body: String? = nil) -> [String: String]? {
        if let meta = data.cache[VulcanHebe.messageMetaKey]?[String(messageId)]?.objectValue {
            return meta.compactMapValues(\.stringValue)
        }
        return body.flatMap(VulcanHebe.parseMessageMeta)
    }

    func setMessageMeta(_ messageId: Int64, _ meta: [String: String]) {
        var all = data.cache[VulcanHebe.messageMetaKey]?.objectValue ?? [:]
        all[String(messageId)] = .object(meta.mapValues { .string($0) })
        data.cache[VulcanHebe.messageMetaKey] = .object(all)
    }

    /// Usuwa metadane wiadomości, których już nie ma.
    func pruneMessageMeta() {
        guard var all = data.cache[VulcanHebe.messageMetaKey]?.objectValue else { return }
        let ids = Set((data.existing?.messages ?? []).map { String($0.id) } + data.messages.map { String($0.id) })
        all = all.filter { ids.contains($0.key) }
        data.cache[VulcanHebe.messageMetaKey] = .object(all)
    }

    /// `[META:uuid=…&globalKey=…&threadKey=…]` na początku treści (format z Androida).
    static func parseMessageMeta(_ body: String) -> [String: String]? {
        guard let match = body.firstMatch("^\\[META:([A-Za-z0-9\\-&=]+)\\]"), match.count > 1 else { return nil }
        var meta: [String: String] = [:]
        for part in match[1].split(separator: "&") {
            let s = String(part)
            meta[s.substringBefore("=")] = s.contains("=") ? s.substringAfter("=") : s
        }
        return meta
    }

    // MARK: Lista wiadomości

    func syncMessages(type: Int, lastSync: Int64?) async throws {
        let folder: Int
        switch type {
        case Message.typeSent: folder = 2
        case Message.typeDeleted: folder = 3
        default: folder = 1
        }
        let endpointId = type == Message.typeSent ? VulcanEndpoint.hebeMessagesSent : VulcanEndpoint.hebeMessagesInbox
        guard let messageBox = session.messageBoxKey else { return }

        let list = try await apiGetList(tag: VulcanEndpoint.tag(endpointId), endpoint: VulcanApi.messageBoxMessages,
                                        filterType: .byMessageBox, lastSync: lastSync, folder: folder,
                                        messageBox: messageBox).list
        processMessages(list, type: type)
        let received = type == Message.typeReceived
        data.setSyncNext(endpointId, syncIn: received ? SYNC_ALWAYS : 24 * 3600,
                         forceFeature: received ? nil : .messagesSent)
    }

    func processMessages(_ list: [JSON], type: Int) {
        for message in list {
            guard let uuid = message.getString("Id") else { continue }
            let id = uuid.crc32
            let globalKey = message.getString("GlobalKey") ?? ""
            let threadKey = message.getString("ThreadKey") ?? ""
            guard let subject = message.getString("Subject"), let content = message.getString("Content"),
                  let sender = message.getJsonObject("Sender") else { continue }

            let sentDate = getDateTime(message, "DateSent")
            let readDate = getDateTime(message, "DateRead", default: 0)

            guard isCurrentYear(millis: sentDate) else { continue }

            let senderId = type == Message.typeReceived ? getTeacherRecipient(sender)?.id : nil

            setMessageMeta(id, ["uuid": uuid, "globalKey": globalKey, "threadKey": threadKey])
            let body = content.replacingOccurrences(of: "\n", with: "<br>")

            var messageObject = Message(profileId: profileId, id: id, type: type, subject: subject, body: body,
                                        senderId: senderId, addedDate: sentDate)

            for receiver in (message.getJsonArray("Receiver") ?? []) where receiver.isObject {
                let recipientId = type == Message.typeSent ? (getTeacherRecipient(receiver)?.id ?? -1) : -1
                let receiverReadDate = receiver.getLong("HasRead") ?? -1
                data.messageRecipients.append(MessageRecipient(profileId: profileId, id: recipientId, replyId: -1,
                                                               readDate: receiverReadDate, messageId: id))
            }

            messageObject.attachmentIds = []
            messageObject.attachmentNames = []
            messageObject.attachmentSizes = []
            for attachment in (message.getJsonArray("Attachments") ?? []) where attachment.isObject {
                guard let fileName = attachment.getString("Name"), let url = attachment.getString("Link") else { continue }
                let attachmentName = "\(fileName):\(url)"
                messageObject.addAttachment(id: attachmentName.crc32, name: attachmentName, size: -1)
            }
            messageObject.hasAttachmentsFlag = !(messageObject.attachmentIds ?? []).isEmpty

            data.messages.append(messageObject)
            let seen = readDate > 0 || type == Message.typeSent
            data.addMetadata(.message, id, seen: seen, notified: seen || (profile?.empty ?? true))
            data.setSeenMetadata.append(Metadata(profileId: profileId, thingType: .message, thingId: id, seen: seen,
                                                 notified: seen))
        }
        pruneMessageMeta()
    }

    // MARK: Oznaczanie jako przeczytane

    func changeMessageStatus(_ message: Message) async throws {
        guard let messageKey = messageMeta(message.id, body: message.body)?["uuid"] else { return }
        try await apiPost(tag: "VulcanHebeMessagesChangeStatus", endpoint: VulcanApi.messageBoxStatus,
                          payload: .object([
                              ("BoxKey", .string(session.messageBoxKey)),
                              ("MessageKey", .string(messageKey)),
                              ("Status", 1),
                          ]))
        data.setSeenMetadata.append(Metadata(profileId: profileId, thingType: .message, thingId: message.id, seen: true,
                                             notified: true))
        if !message.isSent {
            data.messageRecipients.append(MessageRecipient(profileId: profileId, id: -1, replyId: -1,
                                                           readDate: Int64(now().timeIntervalSince1970 * 1000),
                                                           messageId: message.id))
        }
    }

    // MARK: Wysyłanie

    func sendMessage(recipients: [Teacher], subject: String, text: String) async throws {
        let tag = "VulcanHebeSendMessage"
        if session.messageBoxKey == nil || session.messageBoxName == nil {
            try await syncMessageBoxes(lastSync: 0)
        }
        guard let boxKey = session.messageBoxKey, let boxName = session.messageBoxName else {
            throw ApiError.vulcan(.vulcanHebeMissingSenderEntry, tag: tag)
        }

        let uuid = UUID().uuidString.lowercased()
        let globalKey = UUID().uuidString.lowercased()
        let partition = "\(session.symbol ?? "null")-\(session.schoolSymbol ?? "null")"

        var receivers: [HebeValue] = []
        for teacher in recipients {
            guard let loginId = teacher.loginId else { continue }
            let parts = loginId.split(separator: ";", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            let key = parts[safe: 0] ?? loginId
            if Int(key) != nil {
                // stary format (nie-UUID) identyfikatora — odbiorca z poprzedniego API
                throw ApiError(.messageSendFailed,
                               message: "Nie można wysłać wiadomości do odbiorcy \(teacher.fullName) — odśwież listę odbiorców.",
                               tag: tag)
            }
            receivers.append(.object([
                ("Id", .string("\(boxKey)-\(key)")),
                ("Partition", .string(partition)),
                ("Owner", .string(boxKey)),
                ("GlobalKey", .string(key)),
                ("Name", .string(parts[safe: 2])),
                ("Group", .string(parts[safe: 1])),
                ("Initials", ""),
                ("HasRead", 0),
            ]))
        }
        guard !receivers.isEmpty else {
            throw ApiError(.messageSendFailed, message: "Brak odbiorców wiadomości.", tag: tag)
        }

        let sender: HebeValue = .object([
            ("Id", "0"),
            ("Partition", .string(partition)),
            ("Owner", .string(boxKey)),
            ("GlobalKey", .string(boxKey)),
            ("Name", .string(boxName)),
            ("Group", ""),
            ("Initials", ""),
            ("HasRead", 0),
        ])

        try await apiPost(tag: tag, endpoint: VulcanApi.messageBoxSend, payload: .object([
            ("Id", .string(uuid)),
            ("GlobalKey", .string(globalKey)),
            ("Partition", .string(partition)),
            ("ThreadKey", .string(globalKey)), // TODO (Android): właściwy ThreadKey dla odpowiedzi
            ("Subject", .string(subject)),
            ("Content", .string(text)),
            ("Status", 1),
            ("Owner", .string(boxKey)),
            ("DateSent", buildDateTime()),
            ("DateRead", nil),
            ("Sender", sender),
            ("Receiver", .array(receivers)),
            ("Attachments", .array([])),
        ]))

        try await syncMessages(type: Message.typeSent, lastSync: nil)
    }
}
