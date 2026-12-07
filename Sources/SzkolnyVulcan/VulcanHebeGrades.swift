//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiedniki `data/hebe/VulcanHebeGrades.kt` i `data/hebe/VulcanHebeGradeSummary.kt`.
//

import Foundation
import SzkolnyKit

extension VulcanHebe {
    /// Kolor oceny wg nazwy (`Utils.getVulcanGradeColor`).
    static func gradeColor(_ name: String) -> Int {
        let rgb: UInt32
        switch name {
        case "1-", "1", "1+": rgb = 0xffd65757
        case "2-", "2", "2+": rgb = 0xff9071b3
        case "3-", "3", "3+": rgb = 0xffd2ab24
        case "4-", "4", "4+": rgb = 0xff50b6d6
        case "5-", "5", "5+": rgb = 0xff2cbd92
        case "6-", "6", "6+": rgb = 0xff91b43c
        default: rgb = 0xff3D5F9C
        }
        return Int(Int32(bitPattern: rgb))
    }

    /// Liczba jak `DecimalFormat("#.##")` w polskim locale (np. `7,5`).
    static func formatDecimal(_ value: Float) -> String {
        var s = String(format: "%.2f", value)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        if s == "-0" { s = "0" }
        return s.replacingOccurrences(of: ".", with: ",")
    }

    // MARK: Oceny

    func syncGrades(lastSync: Int64?) async throws {
        let list = try await apiGetList(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeGrades), endpoint: VulcanApi.grades,
                                        filterType: .byPupil, lastSync: lastSync).list
        processGrades(list)
        data.setSyncNext(VulcanEndpoint.hebeGrades, syncIn: SYNC_ALWAYS)
    }

    func processGrades(_ list: [JSON]) {
        for grade in list {
            guard let id = grade.getLong("Id") else { continue }

            let column = grade.getJsonObject("Column")
            let category = column?.getJsonObject("Category")
            let categoryText = category?.getString("Name")

            let teacherId = getTeacherId(grade, "Creator") ?? -1
            let subjectId = getSubjectId(column, "Subject") ?? -1

            let description = column?.getString("Name")?.notBlankOrNil
            let comment = grade.getString("Comment")?.notBlankOrNil
            var value = grade.getFloat("Value")
            var weight = column?.getFloat("Weight") ?? 0
            // Android czyta "Numerator " (ze spacją), przez co oceny punktowe nigdy nie są rozpoznawane —
            // tu poprawiony klucz (z zabezpieczeniem przed dzieleniem przez zero).
            let numerator = grade.getFloat("Numerator")
            let denominator = grade.getFloat("Denominator")
            let addedDate = getDateTime(grade, "DateModify")

            var descriptionParts: [String] = []
            var name: String
            if let numerator, let denominator, denominator != 0 {
                let v = numerator / denominator
                value = v
                descriptionParts.append("\(VulcanHebe.formatDecimal(numerator))/\(VulcanHebe.formatDecimal(denominator))")
                weight = 0
                name = "\(Int((v * 100).rounded()))%"
            } else {
                if value == nil { weight = 0 }
                name = grade.getString("Content") ?? ""
            }

            if let comment {
                if name.isEmpty { name = comment } else { descriptionParts.append(comment) }
            }
            var finalDescription = descriptionParts.joined(separator: " ")
            if let description {
                finalDescription = finalDescription.isEmpty ? description : "\(finalDescription) - \(description)"
            }

            let columnColor = column?.getInt("Color") ?? 0
            let color = columnColor == 0 ? VulcanHebe.gradeColor(name) : columnColor

            let gradeObject = Grade(profileId: profileId, id: id, name: name, type: Grade.typeNormal, value: value ?? 0,
                                    weight: weight, color: color, category: categoryText, description: finalDescription,
                                    comment: nil, semester: getSemester(column), teacherId: teacherId,
                                    subjectId: subjectId, addedDate: addedDate)
            data.grades.append(gradeObject)
            data.addMetadata(.grade, id)
        }
    }

    // MARK: Oceny proponowane i końcowe

    func syncGradeSummary(lastSync: Int64?) async throws {
        let list = try await apiGetList(tag: VulcanEndpoint.tag(VulcanEndpoint.hebeGradeSummary),
                                        endpoint: VulcanApi.gradeSummary, filterType: .byPupil, lastSync: lastSync).list
        processGradeSummary(list)
        data.setSyncNext(VulcanEndpoint.hebeGradeSummary, syncIn: 24 * 3600)
    }

    func processGradeSummary(_ list: [JSON]) {
        let semesterNumber = session.studentSemesterNumber
        let entries: [(String, Int)] = [
            ("Entry_1", semesterNumber == 1 ? Grade.typeSemester1Proposed : Grade.typeSemester2Proposed),
            ("Entry_2", semesterNumber == 1 ? Grade.typeSemester1Final : Grade.typeSemester2Final),
        ]
        for grade in list {
            guard let subjectId = getSubjectId(grade, "Subject") else { continue }
            let addedDate = getDateTime(grade, "DateModify")
            for (key, type) in entries {
                guard let entry = grade.getString(key) else { continue }
                let id = subjectId * -100 - Int64(type)
                let gradeObject = Grade(profileId: profileId, id: id, name: entry, type: type,
                                        value: GradesManager.value(of: entry), weight: 0,
                                        color: VulcanHebe.gradeColor(entry), category: "", description: nil, comment: nil,
                                        semester: semesterNumber, teacherId: -1, subjectId: subjectId, addedDate: addedDate)
                data.grades.append(gradeObject)
                data.addMetadata(.grade, id)
            }
        }
    }
}
