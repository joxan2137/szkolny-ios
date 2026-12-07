//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Moduł e-dziennika Librus Synergia (odpowiednik klasy `Librus`).
//

import Foundation
import SzkolnyKit

public final class LibrusEdziennik: Edziennik {
    public init() {}

    public static let loginType: LoginType = .librus

    public static let loginModes: [LoginModeInfo] = [
        LoginModeInfo(
            mode: .librusEmail,
            name: "Konto LIBRUS Rodzina",
            description: "Zaloguj się adresem e-mail i hasłem konta LIBRUS Rodzina (portal.librus.pl). "
                + "Jeśli Librus poprosi o rozwiązanie CAPTCHA, logowanie zostanie dokończone w przeglądarce.",
            fields: [
                LoginField(key: "email", title: "Adres e-mail", hint: "jan.kowalski@example.com", kind: .email),
                LoginField(key: "password", title: "Hasło", kind: .password),
            ],
            oauthURL: LibrusConst.authorizeURL,
            oauthCallbackPrefix: LibrusConst.callbackScheme,
            isRecommended: true),
        LoginModeInfo(
            mode: .librusSynergia,
            name: "Login i hasło Synergii",
            description: "Starszy sposób logowania — login (np. 1234567u) i hasło do Synergii. "
                + "Librus może nie obsługiwać go dla wszystkich kont.",
            fields: [
                LoginField(key: "accountLogin", title: "Login", hint: "1234567u", kind: .text),
                LoginField(key: "accountPassword", title: "Hasło", kind: .password),
            ]),
        LoginModeInfo(
            mode: .librusJst,
            name: "Kod JST",
            description: "Logowanie kodem i PIN-em dla szkół korzystających z Librusa przez jednostkę samorządu terytorialnego.",
            fields: [
                LoginField(key: "accountCode", title: "Kod", hint: "np. 0123456789AB", kind: .text),
                LoginField(key: "accountPin", title: "PIN", kind: .pin),
            ]),
    ]

    // MARK: Logowanie i synchronizacja

    public func firstLogin(_ data: SyncData) async throws {
        try await LibrusContext(data).firstLogin()
    }

    public func sync(_ data: SyncData, features: Set<FeatureType>) async throws {
        guard data.profile != nil else { throw ApiError(.profileMissing) }
        try await LibrusContext(data).sync(features: features)
    }

    // MARK: Wiadomości

    public func getMessage(_ data: SyncData, message: Message) async throws {
        let ctx = LibrusContext(data)
        try await ctx.withRetry {
            try await ctx.login(.messages)
            if ctx.messagesLoginSuccessful {
                try await ctx.messagesGetMessage(message)
            } else {
                try await ctx.synergiaGetMessage(message)
            }
        }
    }

    public func sendMessage(_ data: SyncData, recipients: [Teacher], subject: String, text: String) async throws {
        let ctx = LibrusContext(data)
        try await ctx.withRetry {
            try await ctx.login(.messages)
            guard ctx.messagesLoginSuccessful else {
                throw LibrusErrors.error(.librusMessagesUnavailable, tag: "LibrusMessagesSendMessage")
            }
            try await ctx.messagesSendMessage(recipients: recipients, subject: subject, text: text)
        }
    }

    public func getRecipientList(_ data: SyncData) async throws {
        let ctx = LibrusContext(data)
        try await ctx.withRetry {
            try await ctx.login(.messages)
            guard ctx.messagesLoginSuccessful else {
                throw LibrusErrors.error(.librusMessagesUnavailable, tag: "LibrusMessagesGetRecipientList")
            }
            try await ctx.messagesGetRecipientList()
        }
    }

    // MARK: Ogłoszenia

    public func getAnnouncement(_ data: SyncData, announcement: Announcement) async throws {
        let ctx = LibrusContext(data)
        guard let idString = announcement.idString else { return }
        try await ctx.withRetry {
            try await ctx.login(.api)
            _ = try await ctx.apiGet("SchoolNotices/MarkAsRead/\(idString)", method: "POST",
                                     ignoreErrors: [.librusApiInvalidRequestParams, .librusApiNoticeboardProblem],
                                     tag: "LibrusApiAnnouncementMarkAsRead")
        }
        ctx.setSeenMetadata(.announcement, announcement.id, seen: true, notified: true)
    }

    public func markAllAnnouncementsAsRead(_ data: SyncData) async throws {
        let ctx = LibrusContext(data)
        try await ctx.withRetry {
            try await ctx.login(.synergia)
            try await ctx.synergiaMarkAllAnnouncementsAsRead()
        }
    }

    // MARK: Wydarzenia i załączniki

    public func getEvent(_ data: SyncData, event: Event) async throws {
        // treść pobierana tylko dla zadań domowych ze Synergii
        guard event.isHomework else { return }
        let ctx = LibrusContext(data)
        try await ctx.withRetry {
            try await ctx.login(.synergia)
            try await ctx.synergiaGetHomework(event)
        }
    }

    public func getAttachment(_ data: SyncData, owner: AttachmentOwner, attachmentId: Int64, attachmentName: String) async throws {
        let ctx = LibrusContext(data)
        switch owner {
        case .message(let message):
            try await ctx.withRetry {
                try await ctx.login(.messages)
                if ctx.messagesLoginSuccessful {
                    do {
                        try await ctx.messagesGetAttachment(messageId: message.id, attachmentId: attachmentId, name: attachmentName)
                        return
                    } catch let error as ApiError where error.code == .cancelled || ctx.handlesInternally(error) {
                        throw error
                    } catch {
                        // zapasowo przez Synergię (jak w oryginale, który próbuje obu ścieżek)
                    }
                }
                try await ctx.synergiaGetMessageAttachment(messageId: message.id, attachmentId: attachmentId, name: attachmentName)
            }
        case .event:
            try await ctx.withRetry {
                try await ctx.login(.synergia)
                try await ctx.synergiaGetHomeworkAttachment(attachmentId: attachmentId, name: attachmentName)
            }
        }
    }
}

extension LibrusContext {
    /// Czy błąd jest obsługiwany przez mechanizm ponownego logowania (`withRetry`).
    func handlesInternally(_ error: ApiError) -> Bool {
        switch error.code {
        case .librusPortalAccessDenied, .librusApiAccessDenied, .librusApiTokenExpired, .librusSynergiaAccessDenied,
             .librusMessagesAccessDenied:
            return !internalErrors.contains(error.code)
        default:
            return false
        }
    }
}
