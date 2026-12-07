//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation

/// Powiadomienie o nowych danych (aplikacja iOS zamienia je na `UNNotificationRequest`).
public struct AppNotification: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var profileId: Int
    public var profileName: String
    public var type: MetadataType
    public var title: String
    public var text: String
    public var thingId: Int64?

    public init(id: String, profileId: Int, profileName: String, type: MetadataType, title: String, text: String, thingId: Int64?) {
        self.id = id
        self.profileId = profileId
        self.profileName = profileName
        self.type = type
        self.title = title
        self.text = text
        self.thingId = thingId
    }
}

public enum NotificationBuilder {
    /// Buduje powiadomienia dla nowych elementów (z pominięciem wyłączonych typów).
    public static func build(profile: Profile, data: ProfileData, newMetadata: [Metadata]) -> [AppNotification] {
        let disabled = Set(profile.config.disabledNotifications)
        var result: [AppNotification] = []
        let grouped = Dictionary(grouping: newMetadata.filter { !disabled.contains($0.thingType) }, by: \.thingType)
        let name = profile.name

        func make(_ type: MetadataType, _ id: Int64?, _ title: String, _ text: String) -> AppNotification {
            AppNotification(id: "\(profile.id)-\(type.rawValue)-\(id ?? 0)", profileId: profile.id, profileName: name,
                            type: type, title: title, text: text, thingId: id)
        }

        for (type, items) in grouped.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            for m in items.prefix(10) {
                switch type {
                case .grade:
                    guard let g = data.grades.first(where: { $0.id == m.thingId }) else { continue }
                    let subject = data.subject(g.subjectId)?.longName ?? "przedmiot"
                    let kind: String
                    switch g.type {
                    case Grade.typeSemester1Proposed, Grade.typeSemester2Proposed: kind = "Nowa ocena proponowana"
                    case Grade.typeSemester1Final, Grade.typeSemester2Final: kind = "Nowa ocena semestralna"
                    case Grade.typeYearProposed: kind = "Nowa ocena roczna proponowana"
                    case Grade.typeYearFinal: kind = "Nowa ocena roczna"
                    default: kind = "Nowa ocena"
                    }
                    result.append(make(type, g.id, kind, "\(g.name) z przedmiotu \(subject)"))
                case .event, .homework:
                    guard let e = data.events.first(where: { $0.id == m.thingId }) else { continue }
                    let typeName = data.eventType(e.type)?.name ?? (e.isHomework ? "zadanie domowe" : "wydarzenie")
                    let subject = data.subject(e.subjectId).map { " — \($0.longName)" } ?? ""
                    let title = e.isHomework ? "Nowe zadanie domowe" : "Nowe wydarzenie: \(typeName)"
                    result.append(make(type, e.id, title, "\(e.date.formattedRelative)\(subject): \(e.topic)"))
                case .notice:
                    guard let n = data.notices.first(where: { $0.id == m.thingId }) else { continue }
                    let kind = n.type == Notice.typePositive ? "Nowa pochwała" : n.type == Notice.typeNegative ? "Nowa uwaga negatywna" : "Nowa uwaga"
                    result.append(make(type, n.id, kind, n.text))
                case .attendance:
                    guard let a = data.attendances.first(where: { $0.id == m.thingId }) else { continue }
                    if a.baseType == Attendance.typePresent { continue }
                    let subject = data.subject(a.subjectId)?.longName ?? ""
                    result.append(make(type, a.id, "Nowy wpis frekwencji: \(a.typeName)", "\(a.date.formattedShort) \(subject)"))
                case .lessonChange:
                    guard let l = data.lessons.first(where: { $0.id == m.thingId }) else { continue }
                    let subject = data.subject(l.displaySubjectId)?.longName ?? "lekcja"
                    let what = l.isCancelled ? "Odwołana lekcja" : "Zmiana w planie lekcji"
                    result.append(make(type, l.id, what, "\(l.displayDate?.formattedRelative ?? ""): \(subject)"))
                case .announcement:
                    guard let a = data.announcements.first(where: { $0.id == m.thingId }) else { continue }
                    result.append(make(type, a.id, "Nowe ogłoszenie", a.subject))
                case .message:
                    guard let msg = data.messages.first(where: { $0.id == m.thingId }), msg.isReceived else { continue }
                    let sender = data.teacher(msg.senderId)?.fullName ?? "Nowa wiadomość"
                    result.append(make(type, msg.id, sender, msg.subject))
                case .teacherAbsence:
                    guard let t = data.teacherAbsences.first(where: { $0.id == m.thingId }) else { continue }
                    let teacher = data.teacher(t.teacherId)?.fullName ?? "Nauczyciel"
                    result.append(make(type, t.id, "Nieobecność nauczyciela", "\(teacher): \(t.dateFrom.formattedShort)–\(t.dateTo.formattedShort)"))
                case .luckyNumber:
                    guard let ln = data.luckyNumbers.first(where: { Int64($0.date.value) == m.thingId }) else { continue }
                    let isMine = ln.number == profile.studentNumber
                    result.append(make(type, m.thingId, isMine ? "Masz dziś szczęśliwy numerek!" : "Szczęśliwy numerek",
                                       "\(ln.date.formattedRelative.capitalizedFirst): \(ln.number)"))
                }
            }
            if items.count > 10 {
                result.append(make(type, nil, "Nowe dane", "Oraz \(items.count - 10) innych elementów"))
            }
        }
        return result
    }
}

public extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
