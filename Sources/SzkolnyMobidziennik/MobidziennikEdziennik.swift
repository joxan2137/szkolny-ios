//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Mobidziennik — moduł e-dziennika (odpowiednik `Mobidziennik.kt`, `MobidziennikFeatures.kt`,
// `MobidziennikData.kt`). Dane pochodzą ze zrzutu bazy (`/api/zrzutbazy`) i ze strony WWW szkoły
// (`https://<serwer>.mobidziennik.pl`); API 2 służy tylko do konfiguracji powiadomień push.
//

import Foundation
import SzkolnyKit

public final class MobidziennikEdziennik: Edziennik {
    public init() {}

    public static let loginType: LoginType = .mobidziennik

    public static let loginModes: [LoginModeInfo] = [
        LoginModeInfo(
            mode: .mobidziennikWeb,
            name: "Zaloguj nazwą serwera, loginem i hasłem",
            description: "Podaj dane, których używasz do logowania na stronie MobiDziennika. "
                + "Jako adres serwera możesz wpisać adres strony, na której masz MobiDziennik.",
            fields: [
                LoginField(key: "serverName", title: "Adres", hint: "https://[adres].mobidziennik.pl/", kind: .url,
                           validationRegex: #"^(https?://)?[A-Za-z0-9_\-]+(\.mobidziennik\.pl)?/?.*$"#),
                LoginField(key: "username", title: "Login lub e-mail", kind: .text,
                           validationRegex: #"^[A-Za-z0-9_\-@+.]+$"#),
                LoginField(key: "password", title: "Hasło", kind: .password),
            ],
            isRecommended: true
        ),
    ]

    // MARK: - Pierwsze logowanie

    public func firstLogin(_ data: SyncData) async throws {
        let mobi = MobidziennikData(data)
        data.progress(0.1, "Logowanie do MobiDziennika…")
        let profiles = try await mobi.firstLogin()
        guard !profiles.isEmpty else { throw ApiError(.loginNoStudents, tag: "MobidziennikFirstLogin") }
        data.firstLoginProfiles = profiles
        data.progress(1)
    }

    // MARK: - Synchronizacja

    /// Endpointy dla wybranych funkcji (`MobidziennikFeatures` + `Data.prepare()`), posortowane rosnąco.
    static func endpoints(for features: Set<FeatureType>, data: SyncData) -> [Int] {
        typealias E = MobidziennikEndpoint
        var types = features.isEmpty ? FeatureType.unnecessary : features
        types.formUnion(FeatureType.necessary)
        var ids = Set<Int>()
        for type in types {
            switch type {
            case .timetable: ids.insert(E.webTimetable)
            case .agenda: ids.formUnion([E.apiMain, E.webCalendar])
            case .grades: ids.formUnion([E.apiMain, E.webGrades])
            case .behaviour: ids.insert(E.apiMain) // `WEB_NOTICES` nie działa od 2019 r. (wyłączony na Androidzie)
            case .attendance: ids.insert(E.webAttendance)
            case .homework: ids.insert(E.apiMain)
            case .messagesInbox: ids.formUnion([E.webMessagesInbox, E.webMessagesAll])
            case .messagesSent: ids.formUnion([E.webMessagesSent, E.webMessagesAll])
            case .pushConfig:
                // API 2 służy wyłącznie do rejestracji powiadomień push (Firebase) — na iOS tylko na wyraźne żądanie
                if features.contains(.pushConfig), data.profile?.getStudentData("email")?.notBlankOrNil != nil {
                    ids.insert(E.api2Main)
                }
            case .announcements: break
            default:
                if type.isAlwaysNeeded { ids.formUnion([E.apiMain, E.webAccountEmail]) }
            }
        }
        return ids.filter { data.shouldSync($0) }.sorted()
    }

    public func sync(_ data: SyncData, features: Set<FeatureType>) async throws {
        guard data.profile != nil else { throw ApiError(.profileMissing) }
        let mobi = MobidziennikData(data)
        let endpoints = Self.endpoints(for: features, data: data)

        if endpoints.contains(where: { $0 != MobidziennikEndpoint.api2Main }) {
            data.progress(0.02, "Logowanie do MobiDziennika…")
            try await mobi.loginWeb()
        }

        let count = Double(endpoints.count + 1)
        for (index, endpoint) in endpoints.enumerated() {
            try data.checkCancelled()
            mobi.progressBase = Double(index + 1) / count
            mobi.progressSpan = 1 / count
            data.progress(mobi.progressBase, MobidziennikEndpoint.progressText(endpoint))
            do {
                try await syncEndpoint(endpoint, mobi: mobi)
            } catch {
                if MobidziennikErrors.isFatal(error) || Task.isCancelled { throw error }
                // błąd pojedynczego endpointu nie przerywa synchronizacji
                data.warn(error, tag: MobidziennikEndpoint.tag(endpoint))
            }
        }

        data.profile?.userCode = mobi.userCode
        data.progress(1)
    }

    private func syncEndpoint(_ endpoint: Int, mobi: MobidziennikData) async throws {
        let lastSync = mobi.data.lastSync(endpoint)
        switch endpoint {
        case MobidziennikEndpoint.apiMain: try await mobi.syncApiMain()
        case MobidziennikEndpoint.api2Main: try await mobi.syncApi2Main()
        case MobidziennikEndpoint.webMessagesInbox: try await mobi.syncMessagesInbox()
        case MobidziennikEndpoint.webMessagesSent: try await mobi.syncMessagesSent()
        case MobidziennikEndpoint.webMessagesAll: try await mobi.syncMessagesAll()
        case MobidziennikEndpoint.webCalendar: try await mobi.syncCalendar()
        case MobidziennikEndpoint.webGrades: try await mobi.syncWebGrades()
        case MobidziennikEndpoint.webAccountEmail: try await mobi.syncAccountEmail()
        case MobidziennikEndpoint.webAttendance: try await mobi.syncAttendance(lastSync: lastSync)
        case MobidziennikEndpoint.webTimetable: try await mobi.syncWebTimetable(lastSync: lastSync)
        default: break
        }
    }

    // MARK: - Wiadomości

    public func getMessage(_ data: SyncData, message: Message) async throws {
        try await MobidziennikData(data).getMessage(message)
    }

    public func sendMessage(_ data: SyncData, recipients: [Teacher], subject: String, text: String) async throws {
        try await MobidziennikData(data).sendMessage(recipients: recipients, subject: subject, text: text)
    }

    public func getRecipientList(_ data: SyncData) async throws {
        try await MobidziennikData(data).getRecipientList()
    }

    // MARK: - Wydarzenia i załączniki

    public func getEvent(_ data: SyncData, event: Event) async throws {
        let mobi = MobidziennikData(data)
        if event.isHomework {
            try await mobi.getHomework(event)
        } else {
            try await mobi.getCalendarEvent(event)
        }
    }

    public func getAttachment(_ data: SyncData, owner: AttachmentOwner, attachmentId: Int64, attachmentName: String) async throws {
        try await MobidziennikData(data).getAttachment(owner: owner, attachmentId: attachmentId, attachmentName: attachmentName)
    }
}
