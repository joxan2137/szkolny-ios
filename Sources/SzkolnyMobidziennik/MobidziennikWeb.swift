//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Mobidziennik — endpointy strony WWW: kalendarz klasowy, szczegóły ocen, frekwencja, e-mail konta,
// szczęśliwy numerek, szczegóły zadań domowych i wydarzeń, załączniki (`data/web/*.kt`).
//

import Foundation
import SzkolnyKit

extension MobidziennikData {

    // MARK: - Szczęśliwy numerek (`MobidziennikLuckyNumberExtractor`) — z każdej strony WWW

    func extractLuckyNumber(_ text: String, today: SDate = .today) {
        guard data.profile != nil, text.contains("szczesliwy_numerek"),
              let match = text.firstMatch(MobiRegex.luckyNumber), let number = Int(match[1]) else { return }
        data.luckyNumbers.removeAll { $0.date == today }
        data.luckyNumbers.append(LuckyNumber(profileId: profileId, date: today, number: number))
        if !data.metadata.contains(where: { $0.thingType == .luckyNumber && $0.thingId == Int64(today.value) }) {
            data.addMetadata(.luckyNumber, Int64(today.value), seen: true, notified: profileEmpty)
        }
    }

    // MARK: - E-mail konta (`/dziennik/edytujprofil`)

    func syncAccountEmail() async throws {
        let text = try await webGet(MobidziennikEndpoint.tag(MobidziennikEndpoint.webAccountEmail), "/dziennik/edytujprofil")
        let email = parseAccountEmail(text)
        data.setSyncNext(MobidziennikEndpoint.webAccountEmail, syncIn: (email == nil ? 3 : 7) * MobidziennikConst.day)
    }

    @discardableResult
    func parseAccountEmail(_ text: String) -> String? {
        let email = text.firstMatch(MobiRegex.accountEmail)?[1]
        if let email, email.notBlankOrNil != nil {
            loginEmail = email
        }
        return email
    }

    // MARK: - Kalendarz klasowy (`/dziennik/kalendarzklasowy`)

    func syncCalendar() async throws {
        let text = try await webGet(MobidziennikEndpoint.tag(MobidziennikEndpoint.webCalendar), "/dziennik/kalendarzklasowy")
        try parseCalendar(text)
        data.setSyncNext(MobidziennikEndpoint.webCalendar, syncIn: SYNC_ALWAYS)
    }

    func parseCalendar(_ text: String) throws {
        guard let match = text.firstMatch(MobiRegex.classCalendar),
              let events = try JSON.parse(match[1]).arrayValue else { return }
        for event in events {
            guard let idStr = event.getString("id"), idStr.hasPrefix("kalendarz;") else { continue }
            let idParts = idStr.components(separatedBy: ";")
            guard idParts.count >= 2 else { continue }
            var id = Int64(idParts[safe: 2] ?? "") ?? -1
            guard let studentId = Int(idParts[1]), studentId == self.studentId else { continue }

            guard let dateString = event.getString("start"), let eventDate = SDate.fromYmd(dateString) else { continue }

            let eventType: Int64
            switch event.getString("color")?.lowercased() {
            case "#c54449": eventType = Event.typeShortQuiz
            case "#ab0001": eventType = Event.typeExam
            case "#008928": eventType = Event.typeClassEvent
            case "#b66000": eventType = Event.typeExcursion
            default: eventType = Event.typeInformation
            }

            let title = event.getString("title")
            let comment = event.getString("comment")
            var topic = title ?? ""
            if title != comment, let comment, !comment.isEmpty {
                topic += "\n" + comment
            }
            if id == -1 {
                id = Int64(MobiParse.crc16(topic))
            }

            var e = Event(profileId: profileId, id: id, date: eventDate, time: nil, topic: topic, color: nil,
                          type: eventType, teacherId: -1, subjectId: -1, teamId: teamClassId ?? -1)
            e.isDownloaded = false
            data.events.append(e)
            data.addMetadata(.event, id, seen: profileEmpty, notified: profileEmpty)
        }
    }

    // MARK: - Oceny — szczegóły (`/dziennik/oceny?semestr=N`)

    struct GradeDetails: Equatable {
        var classAverage: Float?
        var addedDate: Int64?
        var color: Int?
    }

    func syncWebGrades() async throws {
        guard let profile = data.profile else { return }
        let text = try await webGet(MobidziennikEndpoint.tag(MobidziennikEndpoint.webGrades), "/dziennik/oceny",
                                    parameters: [("semestr", String(profile.currentSemester))])
        try parseWebGrades(text)
        data.setSyncNext(MobidziennikEndpoint.webGrades, syncIn: SYNC_ALWAYS)
    }

    func parseWebGrades(_ text: String) throws {
        guard let profile = data.profile else { return }
        let doc = HTMLDocument.parse(text)
        let elements = doc.select("table.spis a, table.spis span, table.spis div")

        var gradeCategory = ""
        var gradeColor = -1
        var subjectName = ""
        var details: [Int64: GradeDetails] = [:]

        // Wyrażenia regularne działają na kodzie HTML elementów. Na Androidzie Jsoup formatował go
        // („pretty print”), zwijając białe znaki do pojedynczych spacji — robimy to samo.
        for e in elements {
            switch e.tagName {
            case "div":
                if let m = e.outerHtml.fixWhiteSpaces().firstMatch(MobiRegex.gradesSubjectName) {
                    subjectName = m[1].trimmingCharacters(in: .whitespacesAndNewlines)
                }
            case "span":
                if let m = e.attr("style").firstMatch(MobiRegex.gradesColor), let c = Colors.fromCss(m[1]) {
                    gradeColor = c
                }
                if let m = e.outerHtml.fixWhiteSpaces().firstMatch(MobiRegex.gradesCategory) {
                    gradeCategory = m[1]
                }
            case "a":
                guard let gradeId = Int64(e.attr("rel")) else { continue }
                var addedDate: Int64?
                var semester = 1

                let html = e.html.fixWhiteSpaces()
                let classAverage = html.firstMatch(MobiRegex.gradesClassAverage).flatMap { Float($0[1]) }

                if let m = html.firstMatch(MobiRegex.gradesAddedDate) {
                    // (2) (stycznia) (2019), (12:34:56)
                    let date = SDate(Int(m[3]) ?? 2019, MobiParse.monthFromName(m[2]), Int(m[1]) ?? 1)
                    addedDate = date.combine(with: STime.fromHms(m[4]) ?? STime(0, 0))
                    semester = profile.semester(for: date)
                }

                // oceny nieliczone do średniej nie występują w zrzucie bazy
                if html.matches(MobiRegex.gradesCountToAvg), let m = html.firstMatch(MobiRegex.gradesDetails) {
                    let name = m[1]
                    var description = m[2]
                    let value = Float(m[3]) ?? 0
                    let teacherName = m[4].fixWhiteSpaces()
                    if !m[5].isEmpty {
                        description += "\n" + m[5].replacingRegex(MobiRegex.htmlBr, with: "\n")
                    }
                    var grade = Grade(profileId: profileId, id: gradeId, name: name, type: Grade.typeNormal, value: value,
                                      weight: 0, color: gradeColor, category: gradeCategory,
                                      description: "NLDŚR, \(description)", comment: nil, semester: semester,
                                      teacherId: teacherId(lastFirst: teacherName) ?? -1,
                                      subjectId: subjectId(longName: subjectName) ?? -1,
                                      addedDate: addedDate ?? currentTimeMillis())
                    grade.classAverage = classAverage
                    data.grades.removeAll { $0.id == gradeId }
                    data.grades.append(grade)
                    data.addMetadata(.grade, gradeId, seen: profile.empty, notified: profile.empty)
                }
                details[gradeId] = GradeDetails(classAverage: classAverage, addedDate: addedDate,
                                                color: gradeColor == -1 ? nil : gradeColor)
            default:
                break
            }
        }
        applyGradeDetails(details)
    }

    /// `gradeDao().updateDetails()` — uzupełnia oceny ze zrzutu bazy o średnią klasy, datę dodania i kolor.
    func applyGradeDetails(_ details: [Int64: GradeDetails]) {
        guard !details.isEmpty else { return }
        func update(_ g: inout Grade, _ d: GradeDetails) {
            g.classAverage = d.classAverage
            if let a = d.addedDate { g.addedDate = a }
            if let c = d.color { g.color = c }
        }
        var handled = Set<Int64>()
        for i in data.grades.indices {
            guard let d = details[data.grades[i].id] else { continue }
            update(&data.grades[i], d)
            handled.insert(data.grades[i].id)
        }
        // oceny nieobecne w tej synchronizacji (np. błąd zrzutu bazy) — aktualizacja zapisanych
        for var g in data.existing?.grades ?? [] where !handled.contains(g.id) {
            guard let d = details[g.id] else { continue }
            let before = g
            update(&g, d)
            if g != before { data.grades.append(g) }
        }
    }

    // MARK: - Frekwencja (`/dziennik/frekwencja`, tydzień po tygodniu)

    func syncAttendance(lastSync: Int64?) async throws {
        guard let profile = data.profile else { return }
        let lastSyncDate = lastSync.map { SDate.fromMillis($0) } ?? profile.dateSemester1Start
        var weekStart = SDate.today.weekStart
        var syncWeeks = [weekStart]
        while weekStart >= lastSyncDate && weekStart > profile.dateSemester1Start {
            weekStart = weekStart.adding(days: -7)
            syncWeeks.append(weekStart)
        }
        if let first = syncWeeks.min() {
            data.toRemove.append(.attendanceFrom(first))
        }
        let tag = MobidziennikEndpoint.tag(MobidziennikEndpoint.webAttendance)
        for (i, week) in syncWeeks.enumerated() {
            try data.checkCancelled()
            if syncWeeks.count > 1 {
                data.progress(progressBase + progressSpan * Double(i) / Double(syncWeeks.count),
                              "Pobieranie frekwencji (\(i + 1)/\(syncWeeks.count))…")
            }
            let text = try await webGet(tag, "/dziennik/frekwencja", method: "POST", parameters: [
                ("uczen", String(studentId)),
                ("data_poniedzialek", week.stringYmd),
            ])
            parseAttendance(text)
        }
        data.setSyncNext(MobidziennikEndpoint.webAttendance, syncIn: SYNC_ALWAYS)
    }

    func parseAttendance(_ text: String) {
        var types: [String: String] = [:]
        var typeSymbols: [String] = []
        if let legend = text.firstMatch(MobiRegex.attendanceTypes)?[1] {
            // serwer może zapisać `<br/>` różnie — dzielimy po dowolnym wariancie
            for item in legend.replacingRegex(MobiRegex.htmlBr, with: "\u{1}").components(separatedBy: "\u{1}") {
                var it = item.trimmingCharacters(in: .whitespacesAndNewlines)
                while it.hasSuffix(",") { it.removeLast() }
                let parts = it.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                guard let symbol = parts.first, !symbol.isEmpty else { continue }
                if types[symbol] == nil { typeSymbols.append(symbol) }
                types[symbol] = parts[safe: 1] ?? ""
            }
        }

        for tableMatch in text.allMatches(MobiRegex.attendanceTable) {
            let table = tableMatch[1]

            var lessonDates: [SDate] = []
            var entries: [String] = []
            var ranges: [[String]?] = []

            for m in table.allMatches(MobiRegex.attendanceLessonCount) {
                guard let date = SDate.fromYmd(m[1]) else { continue }
                for _ in 0..<(Int(m[2]) ?? 0) { lessonDates.append(date) }
            }
            entries = table.allMatches(MobiRegex.attendanceEntries).map { $0[1] }

            for columns in table.allMatches(MobiRegex.attendanceColumns) {
                var index = 0
                for column in columns[1].allMatches(MobiRegex.attendanceColumn) {
                    if column[1].contains("colspan") {
                        let colspan = Int(column[1].firstMatch(MobiRegex.attendanceColumnSpan)?[1] ?? "") ?? 0
                        entries.insert(contentsOf: Array(repeating: "", count: colspan), at: min(index, entries.count))
                        ranges.append(contentsOf: Array(repeating: nil, count: colspan))
                        index += colspan
                    } else {
                        ranges.append(column[2].firstMatch(MobiRegex.attendanceRange))
                        index += 1
                    }
                }
            }

            // liczba lekcji musi się zgadzać z liczbą dat i wpisów
            guard ranges.count == lessonDates.count, ranges.count == entries.count else { continue }
            for (i, range) in ranges.enumerated() {
                let lessonDate = lessonDates[i]
                let entry = entries[i]
                guard let range, entry.notBlankOrNil != nil, let startTime = STime.fromHm(range[1]) else { continue }
                let lessons = range[2].components(separatedBy: " / ").compactMap { $0.firstMatch(MobiRegex.attendanceLesson) }
                for (index, lesson) in lessons.enumerated() {
                    processAttendanceEntry(index: index, lesson: lesson, lessonDate: lessonDate, startTime: startTime,
                                           entry: entry, types: types, typeSymbols: typeSymbols)
                }
            }
        }
    }

    private func processAttendanceEntry(index: Int, lesson: [String], lessonDate: SDate, startTime: STime, entry: String,
                                        types: [String: String], typeSymbols: [String]) {
        let topic = lesson[1].substringAfterOrEmpty(" - ").notBlankOrNil
        if topic?.hasPrefix("Lekcja odwołana: ") == true || entry.isEmpty { return }
        let subjectName = lesson[1].substringBefore(" - ").trimmingCharacters(in: .whitespaces)
        let teacherName = lesson[3].fixName()

        let teacherId = teacherId(lastFirst: teacherName) ?? -1
        let subjectId = subjectId(longName: subjectName) ?? -1

        var typeSymbol = ""
        for symbol in typeSymbols where entry.hasPrefix(symbol) && symbol.count > typeSymbol.count {
            typeSymbol = symbol
        }

        var isCustom = false
        let baseType: Int
        switch typeSymbol {
        case ".": baseType = Attendance.typePresent
        case "|": baseType = Attendance.typeAbsent
        case "+": baseType = Attendance.typeAbsentExcused
        case "s": baseType = Attendance.typeBelated
        case "z": baseType = Attendance.typeReleased
        default:
            isCustom = true
            switch typeSymbol {
            case "e", "ep": baseType = Attendance.typePresentCustom
            case "en": baseType = Attendance.typeAbsent
            case "+ₑ": baseType = Attendance.typeAbsentExcused
            default: baseType = Attendance.typeUnknown
            }
        }
        let typeName = types[typeSymbol] ?? ""
        let typeColor: Int?
        switch typeSymbol {
        case "e": typeColor = Colors.argb(0x673ab7)
        case "en": typeColor = Colors.argb(0xec407a)
        case "ep": typeColor = Colors.argb(0x4caf50)
        case "+ₑ": typeColor = Colors.argb(0x795548)
        default: typeColor = nil
        }
        let typeShort = isCustom ? typeSymbol : Self.attendanceTypeShort(baseType)
        let semester = data.profile?.semester(for: lessonDate) ?? 1

        let id = lessonDate.combine(with: startTime) / 6 * 10
            + Int64(Int(MobiParse.javaHashCode(lesson[0])) & 0xFFFF) + Int64(index)

        var attendance = Attendance(profileId: profileId, id: id, baseType: baseType, typeName: typeName,
                                    typeShort: typeShort, typeSymbol: typeSymbol, typeColor: typeColor, date: lessonDate,
                                    startTime: startTime, semester: semester, teacherId: teacherId, subjectId: subjectId)
        attendance.lessonTopic = topic
        data.attendances.append(attendance)
        if baseType != Attendance.typePresent {
            let seen = profileEmpty || baseType == Attendance.typePresentCustom || baseType == Attendance.typeUnknown
            data.addMetadata(.attendance, id, seen: seen, notified: seen)
        }
    }

    /// `AttendanceManager.getTypeShort`.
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

    // MARK: - Zadanie domowe — szczegóły (`/dziennik/wyslijzadanie`)

    func getHomework(_ event: Event) async throws {
        let text = try await webGet("MobidziennikWebGetHomework", "/dziennik/wyslijzadanie/?id_zadania=\(event.id)&uczen=\(studentId)")
        parseHomework(text, event: event)
    }

    func parseHomework(_ text: String, event original: Event) {
        var event = original
        event.attachmentIds = nil
        event.attachmentNames = nil
        for match in text.allMatches(MobiRegex.webAttachment) {
            // załączniki rozwiązań (`zalacznik_rozwiazania`) pomijamy
            guard match[1].isEmpty, let attachmentId = Int64(match[2]) else { continue }
            event.addAttachment(id: attachmentId, name: match[3].htmlDecoded)
        }
        if let m = text.firstMatch(MobiRegex.webHomeworkAddedDate) {
            // (Kowalski Jan), (wtorek), (2) (stycznia) (2019), godzina (12:34:56)
            if let day = Int(m[3]), let year = Int(m[5]) {
                let date = SDate(year, MobiParse.monthFromName(m[4]), day)
                event.addedDate = date.combine(with: STime.fromHms(m[6]) ?? STime(0, 0))
            }
        }
        event.homeworkBody = ""
        event.isDownloaded = true
        data.events.append(event)
        data.eventListReplace = true
    }

    // MARK: - Wydarzenie z kalendarza — szczegóły (`/dziennik/ajaxkalendarzklasowy`)

    func getCalendarEvent(_ event: Event) async throws {
        let text = try await webGet("MobidziennikWebGetEvent", "/dziennik/ajaxkalendarzklasowy", method: "POST", parameters: [
            ("typ", "kalendarz"),
            ("uczen", String(studentId)),
            ("id", String(event.id)),
        ])
        parseCalendarEvent(text, event: event)
    }

    func parseCalendarEvent(_ text: String, event original: Event) {
        var event = original
        if let m = text.firstMatch(MobiRegex.eventContent) {
            let teacher = data.getTeacherByLastFirst(m[2])
            event.topic = m[1]
            event.homeworkBody = m[4].replacingOccurrences(of: "\n", with: "").replacingRegex(MobiRegex.htmlBr, with: "\n")
            event.isDownloaded = true
            event.teacherId = teacher.id
            if let date = SDate.fromYmd(m[3]) { event.addedDate = date.millis }
        }
        data.events.append(event)
        data.eventListReplace = true
    }

    // MARK: - Załączniki

    func getAttachment(owner: AttachmentOwner, attachmentId: Int64, attachmentName: String) async throws {
        let path: String
        switch owner {
        case .message(let message):
            path = "/dziennik/\(message.isSent ? "wiadwyslana" : "wiadodebrana")/?id=\(message.id)"
        case .event(let event):
            path = "/dziennik/wyslijzadanie/?id_zadania=\(event.id)"
        }
        data.downloadedFile = try await webGetFile("MobidziennikWebGetAttachment",
                                                   "\(path)&uczen=\(studentId)&zalacznik=\(attachmentId)",
                                                   fileName: attachmentName)
    }
}
