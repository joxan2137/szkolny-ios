//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Wykonywanie endpointów synchronizacji (`LibrusData`).
//

import Foundation
import SzkolnyKit

extension LibrusContext {
    /// Pobiera i przetwarza jeden endpoint (`LibrusData.useEndpoint`). Nieobsługiwane ID są pomijane (jak w oryginale).
    func useEndpoint(_ id: Int) async throws {
        switch id {
        // API
        case LibrusEndpoint.apiMe: parseMe(try await apiGet("Me", tag: "LibrusApiMe"))
        case LibrusEndpoint.apiSchools: parseSchools(try await apiGet("Schools", tag: "LibrusApiSchools"))
        case LibrusEndpoint.apiClasses: parseClasses(try await apiGet("Classes", tag: "LibrusApiClasses"))
        case LibrusEndpoint.apiVirtualClasses: parseVirtualClasses(try await apiGet("VirtualClasses", tag: "LibrusApiVirtualClasses"))
        case LibrusEndpoint.apiUnits:
            if unitId == 0 {
                data.setSyncNext(LibrusEndpoint.apiUnits, syncIn: 12 * LibrusConst.day)
            } else {
                parseUnits(try await apiGet("Units", tag: "LibrusApiUnits"))
            }
        case LibrusEndpoint.apiUsers: parseUsers(try await apiGet("Users", tag: "LibrusApiUsers"))
        case LibrusEndpoint.apiSubjects: parseSubjects(try await apiGet("Subjects", tag: "LibrusApiSubjects"))
        case LibrusEndpoint.apiClassrooms: parseClassrooms(try await apiGet("Classrooms", tag: "LibrusApiClassrooms"))
        case LibrusEndpoint.apiLessons: parseLessons(try await apiGet("Lessons", tag: "LibrusApiLessons"))
        case LibrusEndpoint.apiTimetables:
            let weekStart = timetableWeekStart()
            let json = try await apiGet("Timetables?weekStart=\(weekStart.stringYmd)", tag: "LibrusApiTimetables")
            parseTimetables(json, weekStart: weekStart)

        case LibrusEndpoint.apiNormalGradeCategories:
            parseGradeCategories(try await apiGet("Grades/Categories", tag: "LibrusApiGradeCategories"))
        case LibrusEndpoint.apiPointGradeCategories:
            parsePointGradeCategories(try await apiGet("PointGrades/Categories", tag: "LibrusApiPointGradeCategories"))
        case LibrusEndpoint.apiDescriptiveGradeCategories:
            parseDescriptiveGradeCategories(try await apiGet("DescriptiveTextGrades/Skills", tag: "LibrusApiDescriptiveGradeCategories"))
        case LibrusEndpoint.apiTextGradeCategories:
            parseTextGradeCategories(try await apiGet("TextGrades/Categories", tag: "LibrusApiTextGradeCategories"))
        case LibrusEndpoint.apiBehaviourGradeCategories:
            parseBehaviourGradeCategories(try await apiGet("BehaviourGrades/Points/Categories", tag: "LibrusApiBehaviourGradeCategories"))
        case LibrusEndpoint.apiNormalGradeComments:
            parseGradeComments(try await apiGet("Grades/Comments", tag: "LibrusApiGradeComments"), behaviour: false)
        case LibrusEndpoint.apiBehaviourGradeComments:
            parseGradeComments(try await apiGet("BehaviourGrades/Points/Comments", tag: "LibrusApiBehaviourGradeComments"),
                               behaviour: true)
        case LibrusEndpoint.apiNormalGrades:
            guard profile != nil else { return }
            parseGrades(try await apiGet("Grades", tag: "LibrusApiGrades"))
        case LibrusEndpoint.apiPointGrades:
            guard profile != nil else { return }
            parsePointGrades(try await apiGet("PointGrades", tag: "LibrusApiPointGrades"))
        case LibrusEndpoint.apiDescriptiveGrades:
            guard profile != nil else { return }
            parseDescriptiveGrades(try await apiGet("BaseTextGrades", tag: "LibrusApiDescriptiveGrades"))
        case LibrusEndpoint.apiTextGrades:
            guard profile != nil else { return }
            parseTextGrades(try await apiGet("DescriptiveGrades", tag: "LibrusApiTextGrades"))
        case LibrusEndpoint.apiBehaviourGrades:
            guard profile != nil else { return }
            parseBehaviourGrades(try await apiGet("BehaviourGrades/Points", tag: "LibrusApiBehaviourGrades"))

        case LibrusEndpoint.apiEventTypes: parseEventTypes(try await apiGet("HomeWorks/Categories", tag: "LibrusApiEventTypes"))
        case LibrusEndpoint.apiEvents: parseEvents(try await apiGet("HomeWorks", tag: "LibrusApiEvents"))
        case LibrusEndpoint.apiHomework: parseHomeworkAssignments(try await apiGet("HomeWorkAssignments", tag: "LibrusApiHomework"))
        case LibrusEndpoint.apiLuckyNumber: parseLuckyNumber(try await apiGet("LuckyNumbers", tag: "LibrusApiLuckyNumber"))
        case LibrusEndpoint.apiNoticeTypes: parseNoticeTypes(try await apiGet("Notes/Categories", tag: "LibrusApiNoticeTypes"))
        case LibrusEndpoint.apiNotices: parseNotices(try await apiGet("Notes", tag: "LibrusApiNotices"))
        case LibrusEndpoint.apiAttendanceTypes:
            parseAttendanceTypes(try await apiGet("Attendances/Types", tag: "LibrusApiAttendanceTypes"))
        case LibrusEndpoint.apiAttendances: parseAttendances(try await apiGet("Attendances", tag: "LibrusApiAttendances"))
        case LibrusEndpoint.apiAnnouncements:
            guard profile != nil else { return }
            parseAnnouncements(try await apiGet("SchoolNotices", tag: "LibrusApiAnnouncements"))
        case LibrusEndpoint.apiPtMeetings: parsePtMeetings(try await apiGet("ParentTeacherConferences", tag: "LibrusApiPtMeetings"))
        case LibrusEndpoint.apiTeacherFreeDays:
            parseTeacherFreeDays(try await apiGet("TeacherFreeDays", tag: "LibrusApiTeacherFreeDays"))

        // Synergia
        case LibrusEndpoint.synergiaInfo: try await syncSynergiaInfo()
        case LibrusEndpoint.synergiaHomework: try await syncSynergiaHomework()
        case LibrusEndpoint.synergiaMessagesReceived: try await syncSynergiaMessages(type: Message.typeReceived)
        case LibrusEndpoint.synergiaMessagesSent: try await syncSynergiaMessages(type: Message.typeSent)

        // Wiadomości
        case LibrusEndpoint.messagesReceived, LibrusEndpoint.messagesSent:
            let type = id == LibrusEndpoint.messagesSent ? Message.typeSent : Message.typeReceived
            if messagesLoginSuccessful {
                try await messagesGetList(type: type)
            } else {
                try await syncSynergiaMessages(type: type)
            }

        default:
            break
        }
    }

    /// Czy błąd endpointu przerywa całą synchronizację.
    static func isFatal(_ error: Error) -> Bool {
        guard let e = error as? ApiError else { return false }
        switch e.code {
        case .cancelled, .noInternet, .timeout, .loginUserActionRequired, .loginInvalidCredentials,
             .librusApiTokenExpired, .librusApiAccessDenied, .librusPortalAccessDenied:
            return true
        default:
            return false
        }
    }

    /// Błędy, które w oryginale są ignorowane (synchronizacja przechodzi dalej bez ostrzeżenia).
    static func isIgnored(_ error: Error) -> Bool {
        guard let e = error as? ApiError else { return false }
        return [.librusApiLuckyNumberNotActive, .librusApiNotesNotActive, .librusApiDeviceRegistered].contains(e.code)
    }

    /// Pełna synchronizacja (`Librus.sync` → `LibrusLogin` → `LibrusData`).
    func sync(features: Set<FeatureType>) async throws {
        let plan = prepare(features: features)
        let total = Double(plan.endpoints.count + 1)

        // logowanie do API jest potrzebne praktycznie zawsze — błąd jest krytyczny
        if plan.loginMethods.contains(.api) {
            data.progress(0.02, "Logowanie do Librusa…")
            try await withRetry { try await login(.api) }
        }

        for (index, endpoint) in plan.endpoints.enumerated() {
            try data.checkCancelled()
            data.progress(Double(index + 1) / total, LibrusEndpoint.progressText(endpoint))
            let method = plan.methods[endpoint] ?? .api
            do {
                try await withRetry {
                    try await login(method)
                    try await useEndpoint(endpoint)
                }
            } catch let error as ApiError where error.code == .timetableNotPublic {
                // plan lekcji nieopublikowany — jak w oryginale tylko zapamiętujemy stan
                timetableNotPublic = true
            } catch {
                if LibrusContext.isIgnored(error) { continue }
                if LibrusContext.isFatal(error) || Task.isCancelled { throw error }
                data.warn(error, tag: "Librus/\(endpoint)")
            }
        }

        if schoolName != nil, apiLogin != nil {
            data.profile?.userCode = userCode
        }
        data.progress(1)
    }
}
