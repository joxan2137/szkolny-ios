//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Moduł e-dziennika Vulcan UONET+ (API Hebe — aplikacja „Dzienniczek+”).
// Odpowiednik `Vulcan.kt`, `VulcanData.kt` (kolejność endpointów, synchronizacja 1. semestru)
// i `firstlogin/VulcanFirstLogin.kt` (gałąź Hebe).
//
// Logowanie przez stronę WWW (CUFS / e-mail i hasło, tryb VULCAN_WEB) nie jest przeniesione — na Androidzie
// jest oznaczone jako testowe, wymaga biblioteki FSLogin (logowanie federacyjne ADFS) i nie ma
// odpowiednika w `LoginMode` na iOS. Szczęśliwy numerek pobierany jest z API Hebe.
//

import Foundation
import SzkolnyKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class VulcanEdziennik: Edziennik {
    public init() {}

    public static let loginType: LoginType = .vulcan

    public static let loginModes: [LoginModeInfo] = [
        LoginModeInfo(
            mode: .vulcanHebe,
            name: "Token, symbol i PIN",
            description: "Zaloguj się do dziennika VULCAN® na komputerze, wybierz zakładkę Dostęp Mobilny, kliknij "
                + "przycisk Zarejestruj urządzenie mobilne. Podaj otrzymany Token, Symbol i PIN w polach poniżej "
                + "(lub zeskanuj kod QR).",
            fields: [
                LoginField(key: "deviceToken", title: "Token", hint: "np. 3S1ABC1", kind: .text,
                           validationRegex: "[A-Za-z0-9]{5,12}"),
                LoginField(key: "symbol", title: "Symbol", hint: "np. powiatwulkanowy", kind: .text,
                           validationRegex: "[A-Za-z0-9_-]+"),
                LoginField(key: "devicePin", title: "PIN", hint: "np. 123456", kind: .pin,
                           validationRegex: "[0-9]+"),
            ],
            isRecommended: true
        ),
    ]

    /// Token Firebase Cloud Messaging przekazywany do API Hebe (opcjonalny). Bez niego wysyłany jest stały
    /// token zastępczy, a konfiguracja powiadomień push (endpoint `push/all`) jest pomijana.
    public static var firebaseToken: String?

    /// Dekoduje kod QR ze strony „Dostęp mobilny” — zwraca wartości pól formularza (`deviceToken`, `symbol`,
    /// `apiUrl`). Wszystkie można przekazać w danych logowania.
    public static func decodeQr(_ content: String) -> [String: String]? {
        VulcanQrDecoder.decode(content)
    }

    // MARK: Wstrzykiwanie zależności (testy)

    /// Zastępczy transport HTTP (domyślnie `data.http`).
    var transport: VulcanTransport?
    /// Zegar (domyślnie bieżący czas).
    var now: () -> Date = { Date() }

    func makeHebe(_ data: SyncData) -> VulcanHebe {
        VulcanHebe(session: VulcanSession(data), transport: transport, now: now)
    }

    func login(_ hebe: VulcanHebe) async throws {
        try await VulcanLoginHebe(hebe: hebe).login()
    }

    // MARK: Pierwsze logowanie

    public func firstLogin(_ data: SyncData) async throws {
        let hebe = makeHebe(data)
        data.progress(0.1, "Rejestrowanie urządzenia w dzienniku Vulcan…")
        try await login(hebe)
        try data.checkCancelled()
        data.progress(0.6, "Pobieranie listy uczniów…")
        let profiles = try await hebe.getStudents(loginStoreId: data.loginStore.id)
        data.firstLoginProfiles = profiles
        data.progress(1.0)
    }

    // MARK: Synchronizacja

    /// Endpointy, które nie zależą od semestru (przy synchronizacji 1. semestru pobierane raz).
    static let firstSemesterSyncExclude: Set<Int> = [
        VulcanEndpoint.hebeMain, VulcanEndpoint.hebePushConfig, VulcanEndpoint.hebeAddressbook,
        VulcanEndpoint.hebeAddressbook2, VulcanEndpoint.hebeTimetable, VulcanEndpoint.hebeExams,
        VulcanEndpoint.hebeHomework, VulcanEndpoint.hebeNotices, VulcanEndpoint.hebeMessageBoxes,
        VulcanEndpoint.hebeMessagesInbox, VulcanEndpoint.hebeMessagesSent, VulcanEndpoint.hebeTeachers,
        VulcanEndpoint.hebeLuckyNumber,
    ]

    /// Wybór endpointów (odpowiednik `Data.prepare` z `VulcanFeatures`), posortowanych rosnąco.
    static func selectEndpoints(_ session: VulcanSession, features: Set<FeatureType>) -> [Int] {
        let syncTypes = (features.isEmpty ? FeatureType.unnecessary : features).union(FeatureType.necessary)
        var ids = Set<Int>()
        for feature in VulcanFeature.all where syncTypes.contains(feature.type) {
            if let shouldSync = feature.shouldSync, !shouldSync(session) { continue }
            for endpoint in feature.endpoints where session.data.shouldSync(endpoint, feature: feature.type) {
                ids.insert(endpoint)
            }
        }
        return ids.sorted()
    }

    public func sync(_ data: SyncData, features: Set<FeatureType>) async throws {
        guard data.profile != nil else { throw ApiError(.profileMissing) }
        let hebe = makeHebe(data)
        data.progress(0, "Logowanie do dziennika Vulcan…")
        try await login(hebe)

        let endpoints = VulcanEdziennik.selectEndpoints(hebe.session, features: features)
        // czasy ostatniej synchronizacji — przed wykonaniem (endpointy je nadpisują)
        var lastSyncs: [Int: Int64] = [:]
        for id in endpoints { lastSyncs[id] = data.lastSync(id) }

        let session = hebe.session
        // pierwsza synchronizacja w 2. semestrze — najpierw dane z 1. semestru
        let firstSemesterSync = session.studentSemesterNumber == 2 && (data.profile?.empty ?? true)
        if firstSemesterSync {
            session.semesterOverride = (session.semester1Id, 1)
        }
        defer { session.semesterOverride = nil }

        for (i, id) in endpoints.enumerated() {
            try data.checkCancelled()
            data.progress(Double(i + 1) / Double(endpoints.count + 1), VulcanEndpoint.progressText(id))
            try await runEndpoint(hebe, id, lastSync: lastSyncs[id])
            if firstSemesterSync && !VulcanEdziennik.firstSemesterSyncExclude.contains(id) {
                session.semesterOverride = (session.semester2Id, 2)
                try await runEndpoint(hebe, id, lastSync: lastSyncs[id])
                session.semesterOverride = (session.semester1Id, 1)
            }
        }
        data.progress(1.0)
    }

    /// Błędy, po których dalsza synchronizacja nie ma sensu.
    static func isFatal(_ error: ApiError) -> Bool {
        [.cancelled, .noInternet, .maintenance, .loginDataMissing, .vulcanHebeCertificateGone,
         .vulcanHebeSignatureError].contains(error.code)
    }

    func runEndpoint(_ hebe: VulcanHebe, _ id: Int, lastSync: Int64?) async throws {
        do {
            switch id {
            case VulcanEndpoint.hebeMain: try await hebe.getStudents(loginStoreId: hebe.data.loginStore.id)
            case VulcanEndpoint.hebePushConfig: try await hebe.syncPushConfig()
            case VulcanEndpoint.hebeAddressbook: try await hebe.syncAddressbook(lastSync: lastSync)
            case VulcanEndpoint.hebeAddressbook2: try await hebe.syncAddressbook2(lastSync: lastSync)
            case VulcanEndpoint.hebeTeachers: try await hebe.syncTeachers()
            case VulcanEndpoint.hebeTimetable: try await hebe.syncTimetable()
            case VulcanEndpoint.hebeExams: try await hebe.syncExams(lastSync: lastSync)
            case VulcanEndpoint.hebeGrades: try await hebe.syncGrades(lastSync: lastSync)
            case VulcanEndpoint.hebeGradeSummary: try await hebe.syncGradeSummary(lastSync: lastSync)
            case VulcanEndpoint.hebeHomework: try await hebe.syncHomework(lastSync: lastSync)
            case VulcanEndpoint.hebeNotices: try await hebe.syncNotices(lastSync: lastSync)
            case VulcanEndpoint.hebeAttendance: try await hebe.syncAttendance(lastSync: lastSync)
            case VulcanEndpoint.hebeLuckyNumber: try await hebe.syncLuckyNumber()
            case VulcanEndpoint.hebeMessageBoxes: try await hebe.syncMessageBoxes(lastSync: lastSync)
            case VulcanEndpoint.hebeMessagesInbox: try await hebe.syncMessages(type: Message.typeReceived, lastSync: lastSync)
            case VulcanEndpoint.hebeMessagesSent: try await hebe.syncMessages(type: Message.typeSent, lastSync: lastSync)
            default: break
            }
        } catch {
            if error is CancellationError { throw ApiError(.cancelled) }
            if let e = error as? ApiError, VulcanEdziennik.isFatal(e) { throw e }
            hebe.data.warn(error, tag: VulcanEndpoint.tag(id))
        }
    }

    // MARK: Wiadomości

    public func getMessage(_ data: SyncData, message: Message) async throws {
        let hebe = makeHebe(data)
        try await login(hebe)
        // Android: wiadomość już przeczytana — bez zapytania (treść jest pobierana podczas synchronizacji)
        let seen = data.existing?.metadata[Metadata.key(.message, message.id)]?.seen ?? false
        if !seen {
            try await hebe.changeMessageStatus(message)
        }
    }

    public func sendMessage(_ data: SyncData, recipients: [Teacher], subject: String, text: String) async throws {
        let hebe = makeHebe(data)
        try await login(hebe)
        try await hebe.sendMessage(recipients: recipients, subject: subject, text: text)
    }

    public func getRecipientList(_ data: SyncData) async throws {
        let hebe = makeHebe(data)
        try await login(hebe)
        if hebe.session.messageBoxKey == nil {
            try await hebe.syncMessageBoxes(lastSync: 0)
        }
        try await hebe.syncAddressbook2(lastSync: 0)
    }

    // MARK: Wydarzenia i załączniki

    public func getEvent(_ data: SyncData, event: Event) async throws {
        // Hebe zwraca pełną treść podczas synchronizacji
        var e = event
        e.homeworkBody = ""
        e.isDownloaded = true
        data.events.append(e)
    }

    public func getAttachment(_ data: SyncData, owner: AttachmentOwner, attachmentId: Int64, attachmentName: String) async throws {
        let tag = "VulcanAttachment"
        // nazwa załącznika: `nazwa_pliku:adres`
        let fileUrl = attachmentName.substringAfter(":")
        let fileName = attachmentName.substringBefore(":")
        guard fileUrl != attachmentName, let url = URL(string: fileUrl), url.scheme?.hasPrefix("http") == true else {
            throw ApiError.vulcan(.vulcanAttachmentDownload, tag: tag)
        }
        let send: VulcanTransport = transport ?? { try await data.http.send($0) }

        // Załączniki Hebe to zwykle linki OneDrive — przekierowanie na `onedrive.live.com/redir?resid=…`
        // zamieniamy na bezpośredni adres `storage.live.com/items/…` (jak `OneDriveDownloadAttachment`).
        let first = try await send(HTTPRequest(url: url, followRedirects: false))
        var fileResponse = first
        if first.isRedirect, let location = first.location {
            let target: String
            if location.contains("onedrive.live.com/redir?resid=") {
                target = VulcanEdziennik.oneDriveDirectUrl(location)
            } else {
                target = URL(string: location, relativeTo: url)?.absoluteString ?? location
            }
            guard let targetUrl = URL(string: target) else { throw ApiError.vulcan(.vulcanAttachmentDownload, tag: tag) }
            fileResponse = try await send(HTTPRequest(url: targetUrl))
        }
        guard fileResponse.isSuccess else {
            throw ApiError(.fileDownload, message: "Nie udało się pobrać pliku (HTTP \(fileResponse.status))",
                           response: fileResponse.text, tag: tag)
        }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("attachments", isDirectory: true)
            .appendingPathComponent("\(data.profileId)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var safeName = fileName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        if safeName.isEmpty { safeName = "zalacznik_\(attachmentId)" }
        let target = dir.appendingPathComponent(safeName)
        try? FileManager.default.removeItem(at: target)
        try fileResponse.body.write(to: target)
        data.downloadedFile = target
    }

    /// `https://onedrive.live.com/redir?resid=X!1&authkey=Y` → `https://storage.live.com/items/X!1?authkey=Y`.
    static func oneDriveDirectUrl(_ location: String) -> String {
        let replaced = location
            .replacingOccurrences(of: "onedrive.live.com/redir?resid=", with: "storage.live.com/items/")
            .replacingOccurrences(of: "?", with: "&")
        guard let r = replaced.range(of: "&") else { return replaced }
        return replaced.replacingCharacters(in: r, with: "?")
    }
}
