//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation

public enum SchoolType: String, Codable, Sendable {
    case standard
    case university
}

/// Typ e-dziennika.
public enum LoginType: Int, Codable, CaseIterable, Sendable, Identifiable {
    case mobidziennik = 1
    case librus = 2
    case vulcan = 4
    case podlasie = 6
    case usos = 7
    case demo = 8

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .mobidziennik: return "Mobidziennik"
        case .librus: return "Librus Synergia"
        case .vulcan: return "Vulcan UONET+"
        case .podlasie: return "Platforma Edukacyjna Podlasie"
        case .usos: return "USOS"
        case .demo: return "Wersja demonstracyjna"
        }
    }

    public var registerName: String { String(describing: self) }

    public var schoolType: SchoolType { self == .usos ? .university : .standard }

    /// Funkcje obsługiwane przez dany e-dziennik.
    public var features: Set<FeatureType> {
        switch self {
        case .mobidziennik:
            return [.timetable, .agenda, .grades, .homework, .behaviour, .attendance, .messagesInbox, .messagesSent,
                    .studentInfo, .studentNumber, .schoolInfo, .classInfo, .teamInfo, .luckyNumber, .teachers,
                    .subjects, .classrooms, .pushConfig]
        case .librus:
            return [.timetable, .agenda, .grades, .homework, .behaviour, .attendance, .messagesInbox, .messagesSent,
                    .announcements, .studentInfo, .studentNumber, .schoolInfo, .classInfo, .teamInfo, .luckyNumber,
                    .teachers, .subjects, .classrooms, .pushConfig]
        case .vulcan:
            return [.timetable, .agenda, .grades, .homework, .behaviour, .attendance, .messagesInbox, .messagesSent,
                    .studentInfo, .studentNumber, .schoolInfo, .classInfo, .teamInfo, .luckyNumber, .teachers,
                    .subjects, .classrooms, .pushConfig]
        case .podlasie:
            return [.timetable, .agenda, .grades, .homework, .studentInfo, .studentNumber, .schoolInfo, .classInfo,
                    .teamInfo, .luckyNumber, .teachers, .subjects, .classrooms]
        case .usos:
            return [.timetable, .agenda, .grades, .studentInfo, .studentNumber, .classInfo, .teamInfo, .teachers,
                    .subjects, .classrooms]
        case .demo:
            return [.timetable, .agenda, .grades, .homework, .behaviour, .attendance, .messagesInbox, .messagesSent,
                    .announcements, .luckyNumber, .teachers, .subjects]
        }
    }
}

/// Tryb logowania w ramach danego e-dziennika.
public enum LoginMode: Int, Codable, CaseIterable, Sendable, Identifiable {
    case mobidziennikWeb = 100
    case librusEmail = 200
    case librusSynergia = 201
    case librusJst = 202
    case vulcanHebe = 402
    case podlasieApi = 600
    case usosOauth = 700
    case demo = 800

    public var id: Int { rawValue }

    public var loginType: LoginType {
        switch self {
        case .mobidziennikWeb: return .mobidziennik
        case .librusEmail, .librusSynergia, .librusJst: return .librus
        case .vulcanHebe: return .vulcan
        case .podlasieApi: return .podlasie
        case .usosOauth: return .usos
        case .demo: return .demo
        }
    }
}

/// Funkcja (rodzaj danych) e-dziennika.
public enum FeatureType: Int, Codable, CaseIterable, Sendable {
    case timetable = 1
    case agenda = 2
    case grades = 3
    case homework = 4
    case behaviour = 5
    case attendance = 6
    case messagesInbox = 7
    case messagesSent = 8
    case announcements = 9

    case alwaysNeeded = 100
    case studentInfo = 101
    case schoolInfo = 102
    case classInfo = 103
    case teamInfo = 104
    case luckyNumber = 105
    case teachers = 106
    case subjects = 107
    case classrooms = 108
    case studentNumber = 109
    case pushConfig = 120

    /// Funkcje pobierane przy każdej synchronizacji.
    public var isAlwaysNeeded: Bool { rawValue >= 100 }

    public var displayName: String {
        switch self {
        case .timetable: return "Plan lekcji"
        case .agenda: return "Terminarz"
        case .grades: return "Oceny"
        case .homework: return "Zadania domowe"
        case .behaviour: return "Zachowanie"
        case .attendance: return "Frekwencja"
        case .messagesInbox: return "Wiadomości odebrane"
        case .messagesSent: return "Wiadomości wysłane"
        case .announcements: return "Ogłoszenia"
        case .luckyNumber: return "Szczęśliwy numerek"
        default: return String(describing: self)
        }
    }

    public static var necessary: Set<FeatureType> { Set(allCases.filter { $0.isAlwaysNeeded }) }
    public static var unnecessary: Set<FeatureType> { Set(allCases.filter { !$0.isAlwaysNeeded }) }
}

/// Typ elementu, do którego odnoszą się metadane (przeczytane / powiadomione).
public enum MetadataType: Int, Codable, CaseIterable, Sendable {
    case grade = 1
    case notice = 2
    case attendance = 3
    case event = 4
    case homework = 5
    case lessonChange = 6
    case announcement = 7
    case message = 8
    case teacherAbsence = 9
    case luckyNumber = 10
}
