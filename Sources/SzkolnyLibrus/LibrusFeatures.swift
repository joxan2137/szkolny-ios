//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Lista funkcji Librusa (`LibrusFeatures`) i wybór endpointów do synchronizacji (`EndpointChooser`).
//

import Foundation
import SzkolnyKit

struct LibrusFeature {
    enum Condition {
        case luckyNumber
    }

    let type: FeatureType
    let endpoints: [(id: Int, method: LibrusLoginMethod)]
    var condition: Condition?

    var priority: Int { endpoints.count }
    var requiredMethods: Set<LibrusLoginMethod> { Set(endpoints.map(\.method)) }

    init(_ type: FeatureType, _ endpoints: [(Int, LibrusLoginMethod)], condition: Condition? = nil) {
        self.type = type
        self.endpoints = endpoints.map { (id: $0.0, method: $0.1) }
        self.condition = condition
    }

    /// `LibrusFeatures` — kolejność ma znaczenie (przy równym priorytecie wygrywa pierwsza funkcja).
    /// Pominięto konfigurację powiadomień push (FCM jest specyficzne dla Androida).
    static let all: [LibrusFeature] = [
        LibrusFeature(.alwaysNeeded, [(LibrusEndpoint.apiLessons, .api)]),

        LibrusFeature(.timetable, [(LibrusEndpoint.apiTimetables, .api), (LibrusEndpoint.apiSubstitutions, .api)]),
        LibrusFeature(.agenda, [
            (LibrusEndpoint.apiEvents, .api), (LibrusEndpoint.apiEventTypes, .api), (LibrusEndpoint.apiPtMeetings, .api),
            (LibrusEndpoint.apiTeacherFreeDayTypes, .api), (LibrusEndpoint.apiTeacherFreeDays, .api),
            (LibrusEndpoint.apiSchoolFreeDays, .api), (LibrusEndpoint.apiClassFreeDays, .api),
        ]),
        LibrusFeature(.grades, [
            (LibrusEndpoint.apiNormalGradeCategories, .api), (LibrusEndpoint.apiPointGradeCategories, .api),
            (LibrusEndpoint.apiDescriptiveGradeCategories, .api),
            // TextGrades/Categories pominięte (to samo co Grades/Categories) — jak w oryginale
            (LibrusEndpoint.apiDescriptiveTextGradeCategories, .api), (LibrusEndpoint.apiBehaviourGradeCategories, .api),
            (LibrusEndpoint.apiNormalGradeComments, .api), (LibrusEndpoint.apiBehaviourGradeComments, .api),
            (LibrusEndpoint.apiNormalGrades, .api), (LibrusEndpoint.apiPointGrades, .api),
            (LibrusEndpoint.apiDescriptiveGrades, .api), (LibrusEndpoint.apiTextGrades, .api),
            (LibrusEndpoint.apiDescriptiveTextGrades, .api), (LibrusEndpoint.apiBehaviourGrades, .api),
        ]),
        // iOS: także kategorie uwag (w oryginale endpoint istnieje, ale nie jest przypisany do żadnej funkcji)
        LibrusFeature(.behaviour, [(LibrusEndpoint.apiNoticeTypes, .api), (LibrusEndpoint.apiNotices, .api)]),
        LibrusFeature(.attendance, [(LibrusEndpoint.apiAttendanceTypes, .api), (LibrusEndpoint.apiAttendances, .api)]),
        LibrusFeature(.announcements, [(LibrusEndpoint.apiAnnouncements, .api)]),

        LibrusFeature(.studentInfo, [(LibrusEndpoint.apiMe, .api)]),
        LibrusFeature(.schoolInfo, [(LibrusEndpoint.apiSchools, .api), (LibrusEndpoint.apiUnits, .api)]),
        LibrusFeature(.classInfo, [(LibrusEndpoint.apiClasses, .api)]),
        LibrusFeature(.teamInfo, [(LibrusEndpoint.apiVirtualClasses, .api)]),
        LibrusFeature(.luckyNumber, [(LibrusEndpoint.apiLuckyNumber, .api)], condition: .luckyNumber),
        LibrusFeature(.teachers, [(LibrusEndpoint.apiUsers, .api)]),
        LibrusFeature(.subjects, [(LibrusEndpoint.apiSubjects, .api)]),
        LibrusFeature(.classrooms, [(LibrusEndpoint.apiClassrooms, .api)]),

        LibrusFeature(.studentInfo, [(LibrusEndpoint.synergiaInfo, .synergia)]),
        LibrusFeature(.studentNumber, [(LibrusEndpoint.synergiaInfo, .synergia)]),
        LibrusFeature(.homework, [(LibrusEndpoint.synergiaHomework, .synergia)]),
        LibrusFeature(.messagesInbox, [(LibrusEndpoint.messagesReceived, .messages)]),
        LibrusFeature(.messagesSent, [(LibrusEndpoint.messagesSent, .messages)]),
    ]
}

enum LibrusEndpointChooser {
    struct Plan: Equatable {
        /// Endpointy w kolejności wykonania (rosnąco wg ID).
        var endpoints: [Int]
        /// Metoda logowania wymagana przez każdy endpoint.
        var methods: [Int: LibrusLoginMethod]
        /// Wszystkie metody logowania (wraz z zależnościami), posortowane.
        var loginMethods: [LibrusLoginMethod]
    }

    /// Odpowiednik `Data.prepare(features, featureTypes, onlyEndpoints)`.
    static func prepare(features requested: Set<FeatureType>,
                        timers: [Int: EndpointTimer],
                        now: Int64 = currentTimeMillis(),
                        isPossible: (LibrusLoginMethod) -> Bool,
                        requiredMethod: (LibrusLoginMethod) -> LibrusLoginMethod?,
                        conditionMet: (LibrusFeature.Condition) -> Bool,
                        onlyEndpoints: Set<Int>? = nil) -> Plan {
        let syncTypes = (requested.isEmpty ? FeatureType.unnecessary : requested).union(FeatureType.necessary)
        let forceFeature = requested.count == 1 ? requested.first : nil

        var possible: [(index: Int, feature: LibrusFeature)] = []
        for (index, feature) in LibrusFeature.all.enumerated() where syncTypes.contains(feature.type) {
            guard feature.requiredMethods.allSatisfy(isPossible) else { continue }
            if let condition = feature.condition, !conditionMet(condition) { continue }
            possible.append((index, feature))
        }
        // sortowanie wg typu funkcji i priorytetu (stabilne), po jednej funkcji każdego typu
        possible.sort { a, b in
            if a.feature.type.rawValue != b.feature.type.rawValue { return a.feature.type.rawValue < b.feature.type.rawValue }
            if a.feature.priority != b.feature.priority { return a.feature.priority < b.feature.priority }
            return a.index < b.index
        }
        var seenTypes = Set<FeatureType>()
        var methods: [Int: LibrusLoginMethod] = [:]
        for (_, feature) in possible where seenTypes.insert(feature.type).inserted {
            for endpoint in feature.endpoints {
                if let onlyEndpoints, !onlyEndpoints.contains(endpoint.id) { continue }
                let timer = timers[endpoint.id] ?? EndpointTimer(profileId: -1, endpointId: endpoint.id)
                let due = onlyEndpoints?.contains(endpoint.id) == true
                    || timer.nextSync == SYNC_ALWAYS
                    || (forceFeature != nil && timer.featureType == forceFeature)
                    || (timer.nextSync != SYNC_NEVER && timer.nextSync < now)
                if due { methods[endpoint.id] = endpoint.method }
            }
        }
        var loginMethods = Set<LibrusLoginMethod>()
        for method in methods.values {
            var m: LibrusLoginMethod? = method
            while let current = m {
                loginMethods.insert(current)
                m = requiredMethod(current)
            }
        }
        return Plan(endpoints: methods.keys.sorted(), methods: methods, loginMethods: loginMethods.sorted())
    }
}

extension LibrusContext {
    func prepare(features: Set<FeatureType>) -> LibrusEndpointChooser.Plan {
        LibrusEndpointChooser.prepare(
            features: features,
            timers: data.endpointTimers,
            isPossible: { [unowned self] in isPossible($0) },
            requiredMethod: { [unowned self] in requiredMethod($0) },
            conditionMet: { [unowned self] condition in
                switch condition {
                case .luckyNumber: return data.shouldSyncLuckyNumber()
                }
            })
    }
}
