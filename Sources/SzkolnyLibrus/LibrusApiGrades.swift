//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Endpointy API Librusa: kategorie i komentarze ocen, oceny (zwykłe, punktowe, opisowe, tekstowe, zachowania).
//

import Foundation
import SzkolnyKit

extension LibrusContext {
    private func categoryColor(_ category: JSON) -> Int {
        category.getJsonObject("Color")?.getInt("Id").map { LibrusConst.color($0) } ?? LibrusConst.colorBlue
    }

    // MARK: Kategorie

    /// `LibrusApiGradeCategories` (`Grades/Categories`)
    func parseGradeCategories(_ json: JSON) {
        for category in json.librusObjects("Categories") {
            guard let id = category.getLong("Id") else { continue }
            let name = category.getString("Name")?.fixWhiteSpaces() ?? ""
            let weight: Float = category.getBoolean("CountToTheAverage") == true ? (category.getFloat("Weight") ?? 0) : 0
            data.addGradeCategory(GradeCategory(profileId: profileId, categoryId: id, weight: weight,
                                                color: categoryColor(category), text: name, type: GradeCategory.typeNormal))
        }
        data.setSyncNext(LibrusEndpoint.apiNormalGradeCategories, syncIn: SYNC_ALWAYS)
    }

    /// `LibrusApiPointGradeCategories` (`PointGrades/Categories`)
    func parsePointGradeCategories(_ json: JSON) {
        for category in json.librusObjects("Categories") {
            guard let id = category.getLong("Id") else { continue }
            let name = category.getString("Name") ?? ""
            let countToAverage = category.getBoolean("CountToTheAverage") ?? true
            let weight: Float = countToAverage ? (category.getFloat("Weight") ?? 0) : 0
            let c = GradeCategory(profileId: profileId, categoryId: id, weight: weight, color: categoryColor(category),
                                  text: name, type: GradeCategory.typePoint)
                .withValueRange(from: category.getFloat("ValueFrom") ?? 0, to: category.getFloat("ValueTo") ?? 0)
            data.addGradeCategory(c)
        }
        data.setSyncNext(LibrusEndpoint.apiPointGradeCategories, syncIn: LibrusConst.day)
    }

    /// `LibrusApiDescriptiveGradeCategories` (`DescriptiveTextGrades/Skills`)
    func parseDescriptiveGradeCategories(_ json: JSON) {
        for category in json.librusObjects("Skills") {
            guard let id = category.getLong("Id") else { continue }
            data.addGradeCategory(GradeCategory(profileId: profileId, categoryId: id, weight: -1, color: categoryColor(category),
                                                text: category.getString("Name") ?? "", type: GradeCategory.typeDescriptive))
        }
        data.setSyncNext(LibrusEndpoint.apiDescriptiveGradeCategories, syncIn: LibrusConst.day)
    }

    /// `LibrusApiTextGradeCategories` (`TextGrades/Categories`)
    func parseTextGradeCategories(_ json: JSON) {
        for category in json.librusObjects("Categories") {
            guard let id = category.getLong("Id") else { continue }
            data.addGradeCategory(GradeCategory(profileId: profileId, categoryId: id, weight: -1, color: categoryColor(category),
                                                text: category.getString("Name") ?? "", type: GradeCategory.typeText))
        }
        data.setSyncNext(LibrusEndpoint.apiTextGradeCategories, syncIn: LibrusConst.day)
    }

    /// `LibrusApiBehaviourGradeCategories` (`BehaviourGrades/Points/Categories`)
    func parseBehaviourGradeCategories(_ json: JSON) {
        for category in json.librusObjects("Categories") {
            guard let id = category.getLong("Id") else { continue }
            let c = GradeCategory(profileId: profileId, categoryId: id, weight: -1, color: LibrusConst.colorBlue,
                                  text: category.getString("Name") ?? "", type: GradeCategory.typeBehaviour)
                .withValueRange(from: category.getFloat("ValueFrom") ?? 0, to: category.getFloat("ValueTo") ?? 0)
            data.addGradeCategory(c)
        }
        data.setSyncNext(LibrusEndpoint.apiBehaviourGradeCategories, syncIn: LibrusConst.week)
    }

    /// `LibrusApiGradeComments` / `LibrusApiBehaviourGradeComments`
    func parseGradeComments(_ json: JSON, behaviour: Bool) {
        let type = behaviour ? GradeCategory.typeBehaviourComment : GradeCategory.typeNormalComment
        for comment in json.librusObjects("Comments") {
            guard let id = comment.getLong("Id"), let text = comment.getString("Text")?.fixWhiteSpaces() else { continue }
            data.addGradeCategory(GradeCategory(profileId: profileId, categoryId: id, weight: -1, color: -1, text: text, type: type))
        }
        data.setSyncNext(behaviour ? LibrusEndpoint.apiBehaviourGradeComments : LibrusEndpoint.apiNormalGradeComments,
                         syncIn: SYNC_ALWAYS)
    }

    // MARK: Oceny

    private func addGradeMetadata(_ id: Int64) {
        let empty = profile?.empty ?? true
        data.metadata.append(Metadata(profileId: profileId, thingType: .grade, thingId: id, seen: empty, notified: empty))
    }

    /// `LibrusApiGrades` (`Grades`)
    func parseGrades(_ json: JSON) {
        guard let profile else { return }
        var improvements: [(historicalId: Int64, newId: Int64)] = []
        var parsed: [Grade] = []
        for grade in json.librusObjects("Grades") {
            guard let id = grade.getLong("Id"), let semester = grade.getInt("Semester") else { continue }
            let categoryId = grade.getJsonObject("Category")?.getLong("Id") ?? -1
            let name = grade.getString("Grade") ?? ""
            let teacherId = grade.getJsonObject("AddedBy")?.getLong("Id") ?? -1
            let subjectId = grade.getJsonObject("Subject")?.getLong("Id") ?? -1
            let addedDate = LibrusUtil.isoMillis(grade.getString("AddDate"))
            let category = data.gradeCategory(categoryId, type: GradeCategory.typeNormal)
            let value = GradesManager.value(of: name)
            let lower = name.lowercased()
            let weight: Float = name == "-" || name == "+" || lower == "np" || lower == "bz" ? 0 : (category?.weight ?? 0)
            let description = grade.librusObjects("Comments").first
                .flatMap { $0.getLong("Id") }
                .flatMap { data.gradeCategory($0, type: GradeCategory.typeNormalComment)?.text } ?? ""

            let type: Int
            if grade.getBoolean("IsConstituent") == true {
                type = Grade.typeNormal
            } else if grade.getBoolean("IsSemester") == true {
                type = semester == 1 ? Grade.typeSemester1Final : Grade.typeSemester2Final
            } else if grade.getBoolean("IsSemesterProposition") == true {
                type = semester == 1 ? Grade.typeSemester1Proposed : Grade.typeSemester2Proposed
            } else if grade.getBoolean("IsFinal") == true {
                type = Grade.typeYearFinal
            } else if grade.getBoolean("IsFinalProposition") == true {
                type = Grade.typeYearProposed
            } else {
                type = Grade.typeNormal
            }

            var g = Grade(profileId: profileId, id: id, name: name, type: type, value: value, weight: weight,
                          color: category?.color ?? -1, category: category?.text ?? "", description: description,
                          comment: nil, semester: semester, teacherId: teacherId, subjectId: subjectId, addedDate: addedDate)
            if let improvement = grade.getJsonObject("Improvement") {
                if let historicalId = improvement.getLong("Id") { improvements.append((historicalId, id)) }
                g.isImprovement = true
            }
            parsed.append(g)
            addGradeMetadata(id)
        }
        // oceny poprawione — wskaż ocenę poprawiającą
        for (historicalId, newId) in improvements {
            guard let index = parsed.firstIndex(where: { $0.id == historicalId }) else { continue }
            parsed[index].parentId = newId
            if parsed[index].name == "nb" { parsed[index].weight = 0 }
        }
        data.grades += parsed
        for type in [Grade.typeNormal, Grade.typeSemester1Final, Grade.typeSemester2Final, Grade.typeSemester1Proposed,
                     Grade.typeSemester2Proposed, Grade.typeYearFinal, Grade.typeYearProposed] {
            data.toRemove.append(.gradesSemesterWithType(profile.currentSemester, type))
        }
        data.setSyncNext(LibrusEndpoint.apiNormalGrades, syncIn: SYNC_ALWAYS)
    }

    /// `LibrusApiPointGrades` (`PointGrades`)
    func parsePointGrades(_ json: JSON) {
        guard let profile else { return }
        for grade in json.librusObjects("Grades") {
            guard let id = grade.getLong("Id"),
                  let teacherId = grade.getJsonObject("AddedBy")?.getLong("Id"),
                  let semester = grade.getInt("Semester"),
                  let subjectId = grade.getJsonObject("Subject")?.getLong("Id"),
                  let name = grade.getString("Grade"),
                  let categoryId = grade.getJsonObject("Category")?.getLong("Id"),
                  let addDate = grade.getString("AddDate") else { continue }
            let value = grade.getFloat("GradeValue") ?? 0
            let category = data.gradeCategory(categoryId, type: GradeCategory.typePoint)
            var g = Grade(profileId: profileId, id: id, name: name, type: Grade.typePointAvg, value: value,
                          weight: category?.weight ?? 0, color: category?.color ?? -1, category: category?.text ?? "",
                          description: nil, comment: nil, semester: semester, teacherId: teacherId, subjectId: subjectId,
                          addedDate: LibrusUtil.isoMillis(addDate))
            g.valueMax = category?.valueTo ?? 0
            data.grades.append(g)
            addGradeMetadata(id)
        }
        data.toRemove.append(.gradesSemesterWithType(profile.currentSemester, Grade.typePointAvg))
        data.setSyncNext(LibrusEndpoint.apiPointGrades, syncIn: SYNC_ALWAYS)
    }

    /// `LibrusApiDescriptiveGrades` (`BaseTextGrades`) — oceny opisowe i tekstowe.
    func parseDescriptiveGrades(_ json: JSON) {
        guard let profile else { return }
        for grade in json.librusObjects("Grades") {
            guard let id = grade.getLong("Id"),
                  let teacherId = grade.getJsonObject("AddedBy")?.getLong("Id"),
                  let semester = grade.getInt("Semester"),
                  let subjectId = grade.getJsonObject("Subject")?.getLong("Id"),
                  let categoryId = grade.getJsonObject("Skill")?.getLong("Id") ?? grade.getJsonObject("Category")?.getLong("Id"),
                  let addDate = grade.getString("AddDate") else { continue }
            let description = grade.getString("Grade")
            let type = grade.getJsonObject("Category") == nil ? Grade.typeDescriptiveText : Grade.typeText
            let category = data.gradeCategory(categoryId, type: type == Grade.typeDescriptiveText
                                              ? GradeCategory.typeDescriptive : GradeCategory.typeNormal)
            let g = Grade(profileId: profileId, id: id, name: " ", type: type, value: 0, weight: 0,
                          color: category?.color ?? -1, category: category?.text, description: description, comment: nil,
                          semester: semester, teacherId: teacherId, subjectId: subjectId, addedDate: LibrusUtil.isoMillis(addDate))
            data.grades.append(g)
            addGradeMetadata(id)
        }
        for type in [Grade.typeDescriptiveText, Grade.typeText] {
            data.toRemove.append(.gradesSemesterWithType(profile.currentSemester, type))
        }
        data.setSyncNext(LibrusEndpoint.apiDescriptiveGrades, syncIn: SYNC_ALWAYS)
    }

    /// `LibrusApiTextGrades` (`DescriptiveGrades`)
    func parseTextGrades(_ json: JSON) {
        guard let profile else { return }
        for grade in json.librusObjects("Grades") {
            guard let id = grade.getLong("Id"),
                  let teacherId = grade.getJsonObject("AddedBy")?.getLong("Id"),
                  let semester = grade.getInt("Semester"),
                  let subjectId = grade.getJsonObject("Subject")?.getLong("Id") else { continue }
            let map = grade.getString("Map")
            let realValue = grade.getString("RealGradeValue")
            guard let name = map ?? realValue,
                  let categoryId = grade.getJsonObject("Skill")?.getLong("Id"),
                  let addDate = grade.getString("AddDate") else { continue }
            let description = map != nil && map != realValue ? (realValue ?? "") : ""
            let category = data.gradeCategory(categoryId, type: GradeCategory.typeDescriptive)
            let g = Grade(profileId: profileId, id: id, name: name, type: Grade.typeDescriptive, value: 0, weight: 0,
                          color: category?.color ?? -1, category: category?.text ?? "", description: description,
                          comment: grade.getString("Phrase"), semester: semester, teacherId: teacherId, subjectId: subjectId,
                          addedDate: LibrusUtil.isoMillis(addDate))
            data.grades.append(g)
            addGradeMetadata(id)
        }
        data.toRemove.append(.gradesSemesterWithType(profile.currentSemester, Grade.typeDescriptive))
        data.setSyncNext(LibrusEndpoint.apiTextGrades, syncIn: SYNC_ALWAYS)
    }

    static let behaviourGradeTypes: [Int: (String, String)] = [
        1: ("wz", "wzorowe"),
        2: ("bdb", "bardzo dobre"),
        3: ("db", "dobre"),
        4: ("popr", "poprawne"),
        5: ("ndp", "nieodpowiednie"),
        6: ("ng", "naganne"),
    ]

    /// `LibrusApiBehaviourGrades` (`BehaviourGrades/Points`)
    func parseBehaviourGrades(_ json: JSON) {
        guard let profile else { return }
        let startColor = Int(Int32(bitPattern: 0xffbdbdbd))
        for semester in [1, 2] {
            let points = semester == 1 ? startPointsSemester1 : startPointsSemester2
            guard points > 0 else { continue }
            let start = semester == 1 ? profile.dateSemester1Start : profile.dateSemester2Start
            let g = Grade(profileId: profileId, id: semester == 1 ? -101 : -102,
                          name: LibrusUtil.formatNumber(Float(points)), type: Grade.typePointSum, value: Float(points),
                          weight: semester == 1 ? 0 : -1, color: startColor, category: "Punkty startowe",
                          description: "Punkty startowe: semestr \(semester)", comment: nil, semester: semester,
                          teacherId: -1, subjectId: 1, addedDate: start.millis)
            data.grades.append(g)
            data.metadata.append(Metadata(profileId: profileId, thingType: .grade, thingId: g.id, seen: true, notified: true))
        }

        for grade in json.librusObjects("Grades") {
            guard let id = grade.getLong("Id") else { continue }
            let value = grade.getFloat("Value")
            let shortName = grade.getString("ShortName")
            let semester = grade.getInt("Semester") ?? profile.currentSemester
            let teacherId = grade.getJsonObject("AddedBy")?.getLong("Id") ?? -1
            let addedDate = grade.getString("AddDate").map { LibrusUtil.isoMillis($0) } ?? currentTimeMillis()
            let text = grade.getString("Text")
            let type = grade.getJsonObject("BehaviourGrade")?.getInt("Id").flatMap { LibrusContext.behaviourGradeTypes[$0] }

            let name: String
            if let type {
                name = type.0
            } else if let value {
                name = (value > 0 ? "+" : "") + LibrusUtil.formatNumber(value)
            } else if let shortName {
                name = shortName
            } else {
                continue
            }
            let colorId: Int
            if let value, value != 0 {
                colorId = value > 0 ? 16 : 26
            } else {
                colorId = 12
            }
            let categoryId = grade.getJsonObject("Category")?.getLong("Id") ?? -1
            let category = data.gradeCategory(categoryId, type: GradeCategory.typeBehaviour)
            let comments: [String] = grade.librusObjects("Comments").compactMap { comment in
                guard let cId = comment.getLong("Id") else { return nil }
                return data.gradeCategory(cId, type: GradeCategory.typeBehaviourComment)?.text
            }
            let description = [type?.1].compactMap { $0 } + comments
            var g = Grade(profileId: profileId, id: id, name: name, type: Grade.typePointSum,
                          value: value ?? category?.valueFrom ?? 0, weight: -1, color: LibrusConst.color(colorId),
                          category: category?.text ?? "",
                          description: text ?? description.joined(separator: " - "),
                          comment: text != nil ? description.joined(separator: " - ") : nil,
                          semester: semester, teacherId: teacherId, subjectId: 1, addedDate: addedDate)
            g.valueMax = category?.valueTo ?? 0
            data.grades.append(g)
            addGradeMetadata(id)
        }
        data.toRemove.append(.gradesSemesterWithType(profile.currentSemester, Grade.typePointSum))
        data.setSyncNext(LibrusEndpoint.apiBehaviourGrades, syncIn: SYNC_ALWAYS)
    }
}
