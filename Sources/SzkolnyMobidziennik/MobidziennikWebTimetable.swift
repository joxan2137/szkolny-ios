//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Mobidziennik — plan lekcji ze strony WWW (`MobidziennikWebTimetable`). Używany dla tygodni spoza zakresu
// „API” (przeszłe / dalsze przyszłe) oraz dla zajęć pozalekcyjnych. Plan jest rysowany blokami
// pozycjonowanymi w procentach — dzień wyznacza pozycja pozioma, godzinę — pionowa.
//

import Foundation
import SwiftSoup
import SzkolnyKit

/// Parser jednej strony planu lekcji.
struct MobidziennikTimetableParser {
    /// Zakresy poziome (%) → dzień.
    private(set) var rangesH: [(ClosedRange<Float>, SDate)] = []
    /// Pozycja pionowa (% × 100) → godzina i numer lekcji.
    private(set) var hoursV: [Int: (STime, Int?)] = [:]

    static func stringToDate(_ s: String) -> SDate? {
        let items = s.split(separator: " ").map(String.init)
        guard let day = Int(items[safe: 0] ?? ""), let year = Int(items[safe: 2] ?? ""),
              let month = MobiParse.monthFromNameOrNil(items[safe: 1] ?? "") else { return nil }
        return SDate(year, month, day)
    }

    mutating func readRangesH(_ html: String) throws {
        guard let htmlH = html.firstMatch(MobiRegex.timetableTop)?[0] else { return }
        let doc = try SwiftSoup.parse(htmlH)
        var posH: Float = 0
        for el in try doc.select("div > div").array() {
            let css = MobiParse.css(try el.attr("style"))
            guard let width = MobiParse.percent(css["width"]) else { continue }
            guard let value = Self.stringToDate(try el.attr("title")) else { continue }
            rangesH.append((posH...(posH + width), value))
            posH += width
        }
    }

    mutating func readRangesV(_ html: String) throws {
        guard let htmlV = html.firstMatch(MobiRegex.timetableLeft)?[0] else { return }
        let doc = try SwiftSoup.parse(htmlV)
        for el in try doc.select("div > div").array() {
            let css = MobiParse.css(try el.attr("style"))
            guard let top = MobiParse.percent(css["top"]) else { continue }
            let values = try el.text().components(separatedBy: " ")
            guard let time = STime.fromHm(values[safe: 0]) else { continue }
            let num = Int(values[safe: 1] ?? "")
            hoursV[Int(top * 100)] = (time, num)
        }
    }

    func rangeH(_ h: Float) -> SDate? {
        rangesH.first { $0.0.contains(h) }?.1
    }

    static func cleanup(_ str: String) -> [String] {
        str.replacingRegex(#"\s+"#, with: " ")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "&lt;small&gt;", with: "$")
            .replacingOccurrences(of: "&lt;/small&gt;", with: "$")
            .replacingOccurrences(of: "&lt;br /&gt;", with: "\n")
            .replacingOccurrences(of: "&lt;br/&gt;", with: "\n")
            .replacingOccurrences(of: "&lt;br&gt;", with: "\n")
            .replacingOccurrences(of: "<br />", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<b>", with: "%")
            .replacingOccurrences(of: "</b>", with: "%")
            .replacingOccurrences(of: "<span>", with: "")
            .replacingOccurrences(of: "</span>", with: "")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    struct Cell {
        var date: SDate
        var startTime: STime
        var endTime: STime
        var lessonNumber: Int?
        var typeName: String?
        var subjectName: String?
        var teacherName: String?
        var teamName: String?
        var classroomName: String?
    }

    /// Rozpoznaje tekst bloku lekcji (przeniesiona heurystyka z Androida).
    static func parseItems(_ input: [String]) -> (type: String?, subject: String?, teacher: String?, team: String?, classroom: String?) {
        var items = input
        var typeName: String?
        var subjectName: String?
        var teacherName: String?
        var classroomName: String?
        var teamName: String?

        func removeFirst(_ item: String) {
            if let idx = items.firstIndex(of: item) { items.remove(at: idx) }
        }

        // powtarzaj, dopóki liczba elementów się zmienia
        var length = 0
        while !items.isEmpty && length != items.count {
            length = items.count
            var i = 0
            while i < items.count {
                if i < 0 { break }
                let item = items[i]
                if item.isEmpty {
                    // puste elementy
                    removeFirst(item)
                    i -= 1
                } else if item.contains(":") && item.contains(" - ") {
                    // godziny „HH:MM - HH:MM” — wyznaczane z pozycji bloku
                    removeFirst(item)
                    i -= 1
                } else if item.hasPrefix("%") {
                    // pogrubiona (krótka) nazwa przedmiotu — pełna nazwa to pierwszy pozostały element
                    removeFirst(item)
                    subjectName = items.isEmpty ? nil : items.removeFirst()
                    i -= 2
                } else if item.hasPrefix("$") {
                    typeName = item.trimmingChar("$")
                    removeFirst(item)
                    i -= 1
                } else if let t = typeName, item.contains(t) || item.contains("</small>") {
                    removeFirst(item)
                    i -= 1
                } else if item.contains("(") && item.contains(")") {
                    classroomName = item.firstMatch(#"\((.*)\)"#)?[1]
                    if let c = classroomName {
                        items[i] = item.replacingOccurrences(of: "(\(c))", with: "").trimmingCharacters(in: .whitespaces)
                    }
                } else if let c = classroomName, item.contains(c) {
                    items[i] = item.replacingOccurrences(of: "(\(c))", with: "").trimmingCharacters(in: .whitespaces)
                } else if item.contains("class=\"wyjatek tooltip\"") {
                    removeFirst(item)
                    i -= 1
                }
                i += 1
            }
        }

        if items.count == 2 && items[0].contains(" - ") {
            let parts = items[0].components(separatedBy: " - ")
            teamName = parts[0]
            teacherName = parts[safe: 1]
        } else if items.count == 2 && typeName?.contains("odwołana") == true {
            teamName = items[0]
        } else if items.count == 4 {
            teamName = items[0]
            teacherName = items[1]
        }
        return (typeName, subjectName, teacherName, teamName, classroomName)
    }

    /// Bloki lekcji ze strony.
    func readCells(_ html: String) -> [Cell] {
        var cells: [Cell] = []
        for match in html.allMatches(MobiRegex.timetableCell) {
            let css = MobiParse.css("\(match[1]);\(match[2])")
            guard let left = MobiParse.percent(css["left"]), let top = MobiParse.percent(css["top"]),
                  let width = MobiParse.percent(css["width"]), let height = MobiParse.percent(css["height"]) else { continue }

            let posH = left + width / 2
            let topInt = Int(top * 100)
            let bottomInt = Int((top + height) * 100)

            guard let lessonDate = rangeH(posH), let (startTime, lessonNumber) = hoursV[topInt],
                  let endTime = hoursV[bottomInt]?.0 else { continue }

            let parsed = Self.parseItems(Self.cleanup(match[3]) + Self.cleanup(match[4]))
            cells.append(Cell(date: lessonDate, startTime: startTime, endTime: endTime, lessonNumber: lessonNumber,
                              typeName: parsed.type, subjectName: parsed.subject, teacherName: parsed.teacher,
                              teamName: parsed.team, classroomName: parsed.classroom))
        }
        return cells
    }
}

extension MobidziennikData {
    private static let timetableTag = "MobidziennikWebTimetable"

    func syncWebTimetable(lastSync: Int64?) async throws {
        let today = SDate.today
        var currentWeekStart = today.weekStart
        let nextWeekEnd = today.weekEnd.adding(days: 7)
        if today.weekDay > 4 {
            currentWeekStart = currentWeekStart.adding(days: 7)
        }
        let startDate = MobiParse.date(data.arguments?.getString("weekStart"))?.weekStart ?? currentWeekStart

        let syncFutureDate = startDate > nextWeekEnd
        let syncPastDate = startDate < currentWeekStart
        let syncExtraLessons = currentTimeMillis() - (lastSync ?? 0) > 2 * MobidziennikConst.day * 1000
        // nic do zrobienia — wszystko jest w „API”
        if !syncFutureDate && !syncPastDate && !syncExtraLessons { return }

        let types: [String] = syncFutureDate || syncPastDate ? ["podstawowy", "pozalekcyjny"] : ["pozalekcyjny"]
        for type in types {
            try data.checkCancelled()
            let html = try await webGet(Self.timetableTag, "/dziennik/planlekcji",
                                        parameters: [("typ", type), ("tydzien", startDate.stringYmd)])
            try parseWebTimetable(html, startDate: startDate, isExtra: type == "pozalekcyjny")
        }
        if types.contains("pozalekcyjny") {
            data.toRemove.append(.timetableBetween(startDate, startDate.adding(days: 7), isExtra: true))
        }
        // po synchronizacji przeszłego/przyszłego tygodnia nie przesuwamy terminu zwykłej synchronizacji
        if !syncFutureDate && !syncPastDate {
            data.setSyncNext(MobidziennikEndpoint.webTimetable, syncIn: SYNC_ALWAYS)
        }
    }

    func parseWebTimetable(_ html: String, startDate: SDate, isExtra: Bool, today: SDate = .today) throws {
        var parser = MobidziennikTimetableParser()
        try parser.readRangesH(html)
        try parser.readRangesV(html)

        var noLessonDays = (0...6).map { startDate.adding(days: $0) }

        for cell in parser.readCells(html) {
            noLessonDays.removeAll { $0 == cell.date }

            let type: Int
            switch cell.typeName {
            case "zastępstwo": type = Lesson.typeChange
            case "lekcja odwołana", "odwołana": type = Lesson.typeCancelled
            default: type = Lesson.typeNormal
            }
            let subject = cell.subjectName.map { data.getSubject(id: nil, name: $0) }
            let teacher = cell.teacherName.map { data.getTeacherByLastFirst($0) }
            let team = cell.teamName.flatMap { name in
                serverName.map { data.getTeam(id: nil, name: name, schoolCode: $0, isTeamClass: false) }
            }

            var lesson = Lesson(profileId: profileId, id: -1)
            lesson.type = type
            if type == Lesson.typeCancelled {
                lesson.oldDate = cell.date
                lesson.oldLessonNumber = cell.lessonNumber
                lesson.oldStartTime = cell.startTime
                lesson.oldEndTime = cell.endTime
                lesson.oldSubjectId = subject?.id
                lesson.oldTeamId = team?.id
            } else {
                lesson.date = cell.date
                lesson.lessonNumber = cell.lessonNumber
                lesson.startTime = cell.startTime
                lesson.endTime = cell.endTime
                lesson.subjectId = subject?.id
                lesson.teacherId = teacher?.id
                lesson.teamId = team?.id
                lesson.classroom = cell.classroomName
            }
            lesson.id = lesson.buildId()
            lesson.ownerId = lesson.buildOwnerId()
            lesson.isExtra = isExtra

            if lesson.type != Lesson.typeNormal {
                // jak na Androidzie: zmiany w planie pobranym ze strony nie generują powiadomień
                let seen = !profileEmpty || cell.date < today
                data.addMetadata(.lessonChange, lesson.id, seen: seen, notified: seen)
            }
            data.lessons.append(lesson)
        }

        // tydzień zajęć podstawowych pobierany jest w całości — zastąp zapisane lekcje
        if !isExtra && !parser.rangesH.isEmpty {
            data.toRemove.append(.timetableBetween(startDate, startDate.adding(days: 6), isExtra: false))
        }
        // znaczniki „brak lekcji” tylko z planu zajęć podstawowych (brak zajęć pozalekcyjnych nie oznacza wolnego dnia)
        guard !isExtra else { return }
        for date in noLessonDays {
            var lesson = Lesson(profileId: profileId, id: Int64(date.value))
            lesson.type = Lesson.typeNoLessons
            lesson.date = date
            data.lessons.append(lesson)
        }
    }
}
