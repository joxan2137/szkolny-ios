//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Testy parsowania stron Synergii (HTML) i modułu wiadomości (XML).
//

import XCTest
@testable import SzkolnyKit
@testable import SzkolnyLibrus

final class LibrusWebTests: XCTestCase {
    typealias F = LibrusFixtures

    private func contextWithTeachers(empty: Bool = false) -> LibrusContext {
        let ctx = LibrusContext(F.syncData(empty: empty))
        ctx.parseUsers(F.json(F.users))
        ctx.parseSubjects(F.json(F.subjects))
        ctx.parseClasses(F.json(F.classes))
        return ctx
    }

    // MARK: Synergia

    func testSynergiaInfo() throws {
        let ctx = LibrusContext(F.syncData())
        try ctx.parseSynergiaInfo(F.synergiaInfo)
        XCTAssertEqual(ctx.data.profile?.studentNumber, 15)
        XCTAssertNotNil(ctx.data.endpointTimers[LibrusEndpoint.synergiaInfo])
    }

    func testSynergiaHomework() throws {
        let date = SDate.today.adding(days: 2)
        let ctx = contextWithTeachers()
        var lesson = Lesson(profileId: 1, id: 1)
        lesson.date = date
        lesson.subjectId = 100
        lesson.startTime = STime(10, 0)
        ctx.data.lessons = [lesson]
        try ctx.parseSynergiaHomework(F.synergiaHomework(date))
        XCTAssertEqual(ctx.data.events.count, 1)
        let e = ctx.data.events[0]
        XCTAssertEqual(e.id, 4321)
        XCTAssertEqual(e.type, Event.typeHomework)
        XCTAssertEqual(e.subjectId, 100)
        XCTAssertEqual(e.teacherId, 10)
        XCTAssertEqual(e.topic, "Zadania 1-5 str. 20")
        XCTAssertEqual(e.date, date)
        XCTAssertEqual(e.time, STime(10, 0))
        XCTAssertEqual(e.teamId, 77)
        XCTAssertFalse(e.isDownloaded)
        XCTAssertEqual(ctx.data.metadata.first?.thingType, .homework)
        XCTAssertEqual(ctx.data.metadata.first?.seen, false)
        XCTAssertEqual(ctx.data.toRemove, [.eventsFutureWithType(Event.typeHomework)])
        XCTAssertEqual(ctx.data.endpointTimers[LibrusEndpoint.synergiaHomework]?.featureType, .homework)

        let params = Dictionary(uniqueKeysWithValues: ctx.synergiaHomeworkParameters())
        XCTAssertEqual(params["dataOd"], SDate.today.stringYmd)
        XCTAssertEqual(params["dataDo"], SDate.today.adding(days: 7).stringYmd)
        XCTAssertEqual(params["przedmiot"], "-1")
    }

    func testSynergiaHomeworkDetails() throws {
        let ctx = LibrusContext(F.syncData())
        let event = Event(profileId: 1, id: 4321, date: SDate(2024, 9, 20), time: nil, topic: "stary", color: nil,
                          type: Event.typeHomework, teacherId: 10, subjectId: 100, teamId: 77)
        let updated = try ctx.parseSynergiaHomeworkDetails(F.synergiaHomeworkDetails, event: event)
        XCTAssertEqual(updated.topic, "Zadania z ułamków")
        XCTAssertEqual(updated.homeworkBody, "Rozwiąż zadania 1-5.\nPokaż obliczenia & wynik.")
        XCTAssertTrue(updated.isDownloaded)
        XCTAssertEqual(updated.attachmentIds, [777])
        XCTAssertEqual(updated.attachmentNames, ["karta.pdf"])
    }

    func testSynergiaMessages() throws {
        let ctx = contextWithTeachers()
        try ctx.parseSynergiaMessages(F.synergiaMessages, type: Message.typeReceived)
        XCTAssertEqual(ctx.data.messages.map(\.id), [9001, 9002])
        let m = ctx.data.messages[0]
        XCTAssertEqual(m.subject, "Spotkanie")
        XCTAssertEqual(m.senderId, 10)
        XCTAssertTrue(m.hasAttachmentsFlag)
        XCTAssertEqual(m.addedDate, SDate.isoToMillis("2024-10-01 12:30:00"))
        XCTAssertEqual(ctx.data.messageRecipients[0].readDate, 0)
        XCTAssertEqual(ctx.data.messageRecipients[1].readDate, 1)
        XCTAssertEqual(ctx.data.messages[1].senderId, 12)
        XCTAssertFalse(ctx.data.messages[1].hasAttachmentsFlag)
        XCTAssertEqual(ctx.data.setSeenMetadata.map(\.seen), [false, true])
        XCTAssertEqual(ctx.data.endpointTimers[LibrusEndpoint.messagesReceived]?.nextSync, SYNC_ALWAYS)
    }

    func testSynergiaMessageDetails() throws {
        let ctx = contextWithTeachers()
        let message = Message(profileId: 1, id: 9001, type: Message.typeReceived, subject: "Spotkanie", body: nil, senderId: 10)
        let updated = try ctx.parseSynergiaMessage(F.synergiaMessageReceived, message: message)
        let body = try XCTUnwrap(updated.body)
        XCTAssertTrue(body.contains("Dzień dobry,") && body.contains("<br") && body.contains("zapraszam."), body)
        XCTAssertEqual(updated.attachmentIds, [555])
        XCTAssertEqual(updated.attachmentNames, ["plan.pdf"])
        XCTAssertTrue(ctx.data.teachers[10]?.isType(Teacher.typeTeacher) ?? false)
        XCTAssertEqual(ctx.data.messageRecipients.first?.id, -1)
        XCTAssertEqual(ctx.data.messageRecipients.first?.readDate, SDate.isoToMillis("2024-10-01 13:00:00"))
        XCTAssertTrue(ctx.data.messageListReplace)

        let ctx2 = contextWithTeachers()
        let sent = Message(profileId: 1, id: 9100, type: Message.typeSent, subject: "Pytanie", body: nil, senderId: nil)
        _ = try ctx2.parseSynergiaMessage(F.synergiaMessageSent, message: sent)
        let recipients = ctx2.data.messageRecipients
        XCTAssertEqual(recipients.map(\.id), [12, 10])
        XCTAssertEqual(recipients[0].readDate, SDate.isoToMillis("2024-10-03 09:00:00"))
        XCTAssertEqual(recipients[1].readDate, 0)
    }

    // MARK: Moduł wiadomości

    func testMessagesList() throws {
        let ctx = contextWithTeachers()
        ctx.parseMessagesList(try LibrusXML.parse(F.messagesInbox), type: Message.typeReceived)
        XCTAssertEqual(ctx.data.messages.count, 2)
        let m = ctx.data.messages[0]
        XCTAssertEqual(m.id, 9001)
        XCTAssertEqual(m.subject, "Spotkanie")
        XCTAssertEqual(m.senderId, 10)
        XCTAssertTrue(m.hasAttachmentsFlag)
        XCTAssertEqual(ctx.data.messageRecipients[0].readDate, SDate.isoToMillis("2024-10-01 13:00:00"))
        // nieznany nadawca — nowy „nauczyciel” z ujemnym ID
        let unknownId = ctx.data.messages[1].senderId ?? 0
        XCTAssertEqual(unknownId, -LibrusUtil.crc16("Tomasz Nieznany"))
        XCTAssertEqual(ctx.data.teachers[unknownId]?.fullName, "Tomasz Nieznany")
        XCTAssertEqual(ctx.data.setSeenMetadata.map(\.seen), [true, false])

        let ctx2 = contextWithTeachers()
        ctx2.parseMessagesList(try LibrusXML.parse(F.messagesOutbox), type: Message.typeSent)
        XCTAssertEqual(ctx2.data.messages.first?.type, Message.typeSent)
        XCTAssertNil(ctx2.data.messages.first?.senderId)
        XCTAssertEqual(ctx2.data.messageRecipients.first?.id, 12)
        XCTAssertEqual(ctx2.data.setSeenMetadata.first?.notified, true)
        XCTAssertEqual(ctx2.data.endpointTimers[LibrusEndpoint.messagesSent]?.featureType, .messagesSent)
    }

    func testMessageDetails() throws {
        let ctx = contextWithTeachers()
        let message = Message(profileId: 1, id: 9001, type: Message.typeReceived, subject: "Spotkanie", body: nil, senderId: 10)
        let body = "Dzień dobry,\nzapraszam <b>wszystkich</b>.<![CDATA[x]]>"
        let updated = try XCTUnwrap(ctx.parseMessage(try LibrusXML.parse(F.getMessage(body: body, received: true)), message: message))
        XCTAssertEqual(updated.body, "Dzień dobry,<br>zapraszam <b>wszystkich</b>.x")
        XCTAssertEqual(updated.attachmentIds, [555, 556])
        XCTAssertEqual(updated.attachmentNames, ["plan.pdf", "lista & zgody.docx"])
        let teacher = ctx.data.teachers[10]
        XCTAssertEqual(teacher?.loginId, "u10")
        XCTAssertTrue(teacher?.isType(Teacher.typeParent) ?? false)
        XCTAssertEqual(teacher?.typeDescription, "7b")
        XCTAssertEqual(ctx.data.messageRecipients.first?.readDate, SDate.isoToMillis("2024-10-01 13:00:00"))
        XCTAssertEqual(ctx.data.setSeenMetadata.first?.seen, true)

        let ctx2 = contextWithTeachers()
        let sent = Message(profileId: 1, id: 9100, type: Message.typeSent, subject: "Pytanie", body: nil, senderId: nil)
        _ = ctx2.parseMessage(try LibrusXML.parse(F.getMessage(body: "Treść", received: false)), message: sent)
        XCTAssertEqual(ctx2.data.messageRecipients.map(\.id), [12, -1])
        XCTAssertEqual(ctx2.data.messageRecipients[1].readDate, 0)
        XCTAssertEqual(ctx2.data.teachers[12]?.loginId, "u12")
        XCTAssertEqual(LibrusContext.messagesSenderType(50).description, "Jednostka Samorządu Terytorialnego")
    }

    func testRecipientList() throws {
        let types = LibrusContext.parseRecipientTypes(try LibrusXML.parse(F.recipientTypes))
        XCTAssertEqual(types.map(\.id), ["teachers", "contactsGroups", "parentsCouncil", "sadmin"])
        XCTAssertEqual(types[0].name, "Nauczyciele")

        let ctx = contextWithTeachers()
        ctx.parseRecipientList(LibrusXML.toJSON(try LibrusXML.parse(F.recipientsTeachers)), typeId: "teachers", typeName: "Nauczyciele")
        XCTAssertEqual(ctx.data.teachers[10]?.loginId, "10")
        XCTAssertTrue(ctx.data.teachers[10]?.isType(Teacher.typeTeacher) ?? false)
        XCTAssertEqual(ctx.data.teachers[13]?.name, "Adam")
        XCTAssertEqual(ctx.data.teachers[13]?.surname, "Lewandowski")

        ctx.parseRecipientList(LibrusXML.toJSON(try LibrusXML.parse(F.recipientsCouncil)), typeId: "parentsCouncil",
                               typeName: "Rada rodziców")
        let council = ctx.data.teachers[20]
        XCTAssertEqual(council?.fullName, "Jan Kowalczyk")
        XCTAssertTrue(council?.isType(Teacher.typeParentsCouncil) ?? false)
        XCTAssertEqual(council?.typeDescription, "Klasa 7b: przewodniczący")

        ctx.parseRecipientList(LibrusXML.toJSON(try LibrusXML.parse(F.recipientsSadmin)), typeId: "sadmin", typeName: "Pomoc")
        XCTAssertEqual(ctx.data.teachers[2]?.fullName, "Pomoc Techniczna Librus")
        XCTAssertTrue(ctx.data.teachers[2]?.isType(Teacher.typeSuperAdmin) ?? false)
    }

    func testSendMessage() throws {
        var a = Teacher(profileId: 1, id: 10, name: "Maria", surname: "Nowak")
        a.loginId = "10"
        let b = Teacher(profileId: 1, id: 11, name: "Bez", surname: "Loginu")
        let params = Dictionary(uniqueKeysWithValues: LibrusContext.sendMessageParameters(recipients: [a, b], subject: "Temat",
                                                                                          text: "Treść"))
        XCTAssertEqual(params["receivers"], "10")
        XCTAssertEqual(params["topic"], Data("Temat".utf8).base64EncodedString())
        XCTAssertEqual(params["actions"], Data("<Actions/>".utf8).base64EncodedString())

        let ok = LibrusXML.toJSON(try LibrusXML.parse("<response><SendMessage><status>ok</status><data>9200</data></SendMessage></response>"))
        XCTAssertEqual(try LibrusContext.parseSendMessageResponse(ok), 9200)
        let fail = LibrusXML.toJSON(try LibrusXML.parse("<response><SendMessage><status>fail</status></SendMessage></response>"))
        XCTAssertThrowsError(try LibrusContext.parseSendMessageResponse(fail)) {
            XCTAssertEqual(($0 as? ApiError)?.code, .messageSendFailed)
        }
    }

    func testSandboxLinks() {
        XCTAssertEqual(LibrusContext.parseSandboxLink("https://sandbox.librus.pl/index.php?action=CSDownloadFailed"), .failed)
        XCTAssertEqual(LibrusContext.parseSandboxLink("https://sandbox.librus.pl/index.php?action=CSTryToDownload&singleUseKey=ab_12"),
                       .key("ab_12"))
        XCTAssertEqual(LibrusContext.parseSandboxLink("https://example.com/file/abc"), .direct("https://example.com/file/abc/get"))
    }

    // MARK: XML

    func testXMLToJSON() throws {
        let doc = try LibrusXML.parse("<response><GetListForType><data><ArrayItem><id>1</id><label>A</label></ArrayItem>" +
                                      "<ArrayItem><id>2</id><label>B</label></ArrayItem></data><one attr=\"x\">t</one></GetListForType></response>")
        let json = LibrusXML.toJSON(doc)
        let items = json.getJsonObject("response")?.getJsonObject("GetListForType")?.getJsonObject("data")?["ArrayItem"]?.arrayValue
        XCTAssertEqual(items?.count, 2)
        XCTAssertEqual(items?[1].getLong("id"), 2)
        XCTAssertEqual(items?[0].getString("label"), "A")
        let one = json.getJsonObject("response")?.getJsonObject("GetListForType")?.getJsonObject("one")
        XCTAssertEqual(one?.getString("attr"), "x")
        XCTAssertEqual(one?.getString("content"), "t")

        XCTAssertEqual(LibrusXML.requestBody([("messageId", "5"), ("topic", "a<b&c")]),
                       "<service><header/><data><messageId>5</messageId><topic>a&lt;b&amp;c</topic></data></service>")
        // tolerancyjne parsowanie uszkodzonego XML
        let broken = try LibrusXML.parse("<response><data><a>1</a><b>x & y</b></data></response>")
        XCTAssertEqual(broken.selectText("response data a"), "1")
    }
}
