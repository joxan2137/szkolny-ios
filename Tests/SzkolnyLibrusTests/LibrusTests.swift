//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Testy logowania, mapowania błędów, wyboru endpointów i pierwszego logowania (bez sieci).
//

import XCTest
@testable import SzkolnyKit
@testable import SzkolnyLibrus

final class LibrusTests: XCTestCase {
    typealias F = LibrusFixtures

    // MARK: Tryby logowania

    func testLoginModes() {
        XCTAssertEqual(LibrusEdziennik.loginType, .librus)
        let modes = LibrusEdziennik.loginModes
        XCTAssertEqual(modes.map(\.mode), [.librusEmail, .librusSynergia, .librusJst])
        XCTAssertEqual(modes[0].fields.map(\.key), ["email", "password"])
        XCTAssertTrue(modes[0].isRecommended)
        XCTAssertEqual(modes[0].oauthCallbackPrefix, "app")
        XCTAssertEqual(modes[1].fields.map(\.key), ["accountLogin", "accountPassword"])
        XCTAssertEqual(modes[2].fields.map(\.key), ["accountCode", "accountPin"])
        XCTAssertFalse(modes[1].isRecommended)
    }

    // MARK: Portal

    func testPortalLoginFormParsing() {
        let form = LibrusPortalPage.parseLoginForm(F.portalLoginPage)
        XCTAssertEqual(form.csrfToken, "AbC123+/=_-xyz")
        XCTAssertEqual(form.action, "https://portal.librus.pl/konto-librus/login/action")
        XCTAssertEqual(form.hiddenInputs, ["_token": "tok&en", "client": "dru"])
        XCTAssertEqual(LibrusPortalPage.checkError(F.portalLoginPage), .none)
    }

    func testPortalLocationParsing() {
        XCTAssertEqual(LibrusPortalPage.parseLocation("app://librus?code=def502&state=x"), .code("def502"))
        XCTAssertEqual(LibrusPortalPage.parseLocation("https://portal.librus.pl/oauth2/rejected_client"), .rejectedClient)
        XCTAssertEqual(LibrusPortalPage.parseLocation("/konto-librus/login"), .redirect("/konto-librus/login"))
        XCTAssertEqual(LibrusPortalPage.code(fromCallback: "app://librus?code=abc%2Fdef"), "abc/def")
        XCTAssertNil(LibrusPortalPage.code(fromCallback: "app://librus?error=access_denied"))
    }

    func testPortalPageErrors() {
        XCTAssertEqual(LibrusPortalPage.checkError("<p>Sesja logowania wygasła</p>"), .error(.librusPortalCsrfExpired))
        XCTAssertEqual(LibrusPortalPage.checkError("Upewnij się, że nie masz włączonego Caps Lock"), .error(.loginInvalidCredentials))
        XCTAssertEqual(LibrusPortalPage.checkError("Podany adres e-mail jest nieprawidłowy."), .error(.loginInvalidCredentials))
        XCTAssertEqual(LibrusPortalPage.checkError(F.portalCaptchaPage), .captcha(siteKey: "6Lc-site-key"))
        XCTAssertEqual(LibrusPortalPage.checkError("librus_account_settings_main robotem"), .none)
    }

    func testCaptchaRequiresUserAction() throws {
        let data = F.syncData(mode: .librusEmail, withProfile: false)
        let ctx = LibrusContext(data)
        let error = try XCTUnwrap(ctx.portalPageError(F.portalCaptchaPage, tag: "test"))
        XCTAssertEqual(error.code, .loginUserActionRequired)
        guard case .oauth(let url, let scheme, let loginData)? = error.userAction else {
            return XCTFail("brak akcji użytkownika")
        }
        XCTAssertEqual(url, LibrusConst.authorizeURL)
        XCTAssertEqual(scheme, "app")
        XCTAssertEqual(loginData.getString("email"), "jan@example.com")

        // CAPTCHA bez klucza strony — błąd akcji
        XCTAssertEqual(ctx.portalPageError("<div>g-recaptcha</div>", tag: "test")?.code, .librusPortalActionError)
    }

    func testPortalTokenResponse() throws {
        let data = F.syncData(mode: .librusEmail, withProfile: false)
        let ctx = LibrusContext(data)
        try ctx.applyPortalToken(F.response(200, #"{"access_token":"acc","refresh_token":"ref","expires_in":3600}"#), tag: "t")
        XCTAssertEqual(data.loginStore.getLoginData("accessToken"), "acc")
        XCTAssertEqual(data.loginStore.getLoginData("refreshToken"), "ref")
        XCTAssertEqual(data.loginStore.data.getLong("tokenExpiryTime"), 1_725_271_200 + 3600)

        XCTAssertThrowsError(try ctx.applyPortalToken(F.response(400, #"{"error":"invalid_grant","hint":"Authorization code has been revoked"}"#), tag: "t")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .librusPortalCodeRevoked)
        }
        XCTAssertThrowsError(try ctx.applyPortalToken(F.response(400, #"{"error":"invalid_request","hint":"Check the `refresh_token` parameter"}"#), tag: "t")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .librusPortalNoRefresh)
        }
    }

    func testApiTokenResponse() throws {
        let data = F.syncData(mode: .librusSynergia, withProfile: false)
        let ctx = LibrusContext(data)
        try ctx.applyApiToken(F.response(200, #"{"access_token":"api","refresh_token":"apiref","expires_in":86400}"#), tag: "t")
        XCTAssertEqual(ctx.apiAccessToken, "api")
        XCTAssertEqual(ctx.apiRefreshToken, "apiref")
        XCTAssertEqual(ctx.apiTokenExpiryTime, 1_725_271_200 + 86400)

        XCTAssertThrowsError(try ctx.applyApiToken(F.response(400, #"{"error":"invalid_grant"}"#), tag: "t")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .loginInvalidCredentials)
        }
        XCTAssertThrowsError(try ctx.applyApiToken(F.response(400, #"{"error":"librus_captcha_needed"}"#), tag: "t")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .loginCaptchaRequired)
        }
        XCTAssertThrowsError(try ctx.applyApiToken(F.response(503, "Maintenance"), tag: "t")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .maintenance)
        }
    }

    // MARK: Odpowiedzi API

    private func apiError(_ status: Int, _ body: String, ignore: Set<ErrorCode> = []) -> ErrorCode? {
        do {
            _ = try LibrusResponse.api(status: status, body: Data(body.utf8), text: body, ignoreErrors: ignore, tag: "t")
            return nil
        } catch {
            return (error as? ApiError)?.code
        }
    }

    func testApiErrorMapping() {
        XCTAssertNil(apiError(200, #"{"Me":{}}"#))
        XCTAssertEqual(apiError(401, #"{"Status":"Error","Code":"TokenIsExpired"}"#), .librusApiTokenExpired)
        XCTAssertEqual(apiError(401, ""), .librusApiAccessDenied)
        XCTAssertEqual(apiError(403, #"{"Code":"AccessDeny","Message":"Student timetable is not public"}"#), .timetableNotPublic)
        XCTAssertEqual(apiError(403, #"{"Code":"AccessDeny","Message":"Other"}"#), .librusApiResourceAccessDenied)
        XCTAssertEqual(apiError(404, #"{"Code":"LuckyNumberIsNotActive"}"#), .librusApiLuckyNumberNotActive)
        XCTAssertEqual(apiError(503, "{}"), .maintenance)
        XCTAssertNil(apiError(400, #"{"Code":"InvalidRequest"}"#, ignore: [.librusApiInvalidRequestParams]))
    }

    func testSynergiaAndMessagesResponses() {
        XCTAssertNoThrow(try LibrusResponse.synergia("Witaj, jesteś zalogowany", tag: "t"))
        XCTAssertThrowsError(try LibrusResponse.synergia("<img src=\"stop.png\">", tag: "t")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .librusSynergiaAccessDenied)
        }
        XCTAssertThrowsError(try LibrusResponse.messages("<response><status>error</status></response>", tag: "t")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .librusMessagesError)
        }
        XCTAssertThrowsError(try LibrusResponse.messages("<message>Nie odnaleziono wiadomości.</message>", tag: "t")) {
            XCTAssertEqual(($0 as? ApiError)?.code, .messageNotFound)
        }
        XCTAssertNoThrow(try LibrusResponse.messages(F.messagesInbox, tag: "t"))
    }

    func testMessagesLoginEvaluation() {
        typealias L = LibrusMessagesLogin
        XCTAssertEqual(L.evaluate(location: "https://wiadomosci.librus.pl/MultiDomainLogon?x=1", text: ""),
                       .follow("https://wiadomosci.librus.pl/MultiDomainLogon?x=1"))
        XCTAssertEqual(L.evaluate(location: "https://wiadomosci.librus.pl/AutoLogon", text: ""), .success)
        XCTAssertEqual(L.evaluate(location: nil, text: "grecaptcha.ready(function(){})"), .unavailable)
        XCTAssertEqual(L.evaluate(location: nil, text: "<status>ok</status>"), .success)
        XCTAssertEqual(L.evaluate(location: nil, text: "<error>eAccessDeny</error>"), .unavailable)
        XCTAssertEqual(L.evaluate(location: nil, text: "OffLine"), .error(.librusMessagesMaintenance))
        XCTAssertEqual(L.evaluate(location: nil, text: "?"), .error(.librusMessagesOther))
    }

    // MARK: Ponawianie

    func testRetryAfterExpiredToken() async throws {
        let data = F.syncData()
        let ctx = LibrusContext(data)
        ctx.apiAccessToken = "stary"
        ctx.apiTokenExpiryTime = currentTimeMillis() / 1000 + 3600
        ctx.satisfyLoginMethods()
        XCTAssertTrue(ctx.loginMethods.contains(.api))

        var attempts = 0
        let result: Int = try await ctx.withRetry {
            attempts += 1
            if attempts == 1 { throw ApiError(.librusApiTokenExpired) }
            return 42
        }
        XCTAssertEqual(result, 42)
        XCTAssertEqual(attempts, 2)
        XCTAssertFalse(ctx.loginMethods.contains(.api))
        XCTAssertEqual(ctx.apiTokenExpiryTime, 0)

        // ten sam błąd po raz drugi — koniec
        do {
            _ = try await ctx.withRetry { () -> Int in throw ApiError(.librusApiTokenExpired) }
            XCTFail("oczekiwano błędu")
        } catch {
            XCTAssertEqual((error as? ApiError)?.code, .librusApiTokenExpired)
        }
        // błąd nieobsługiwany — bez ponawiania
        attempts = 0
        do {
            _ = try await ctx.withRetry { () -> Int in
                attempts += 1
                throw ApiError(.librusApiOther)
            }
        } catch {}
        XCTAssertEqual(attempts, 1)
    }

    func testLoginChains() {
        let email = LibrusContext(F.syncData(mode: .librusEmail))
        XCTAssertEqual(email.loginChain(.messages), [.portal, .api, .synergia, .messages])
        let synergia = LibrusContext(F.syncData(mode: .librusSynergia))
        XCTAssertEqual(synergia.loginChain(.synergia), [.api, .synergia])
        XCTAssertFalse(synergia.isPossible(.portal))
    }

    // MARK: Wybór endpointów

    func testEndpointChooserAllFeatures() {
        let ctx = LibrusContext(F.syncData(mode: .librusEmail))
        let plan = ctx.prepare(features: [])
        XCTAssertEqual(plan.endpoints, plan.endpoints.sorted())
        for id in [LibrusEndpoint.apiMe, LibrusEndpoint.apiLessons, LibrusEndpoint.apiTimetables, LibrusEndpoint.apiNormalGrades,
                   LibrusEndpoint.apiNoticeTypes, LibrusEndpoint.apiAnnouncements, LibrusEndpoint.apiLuckyNumber,
                   LibrusEndpoint.synergiaInfo, LibrusEndpoint.synergiaHomework, LibrusEndpoint.messagesReceived,
                   LibrusEndpoint.messagesSent] {
            XCTAssertTrue(plan.endpoints.contains(id), "brak \(id)")
        }
        XCTAssertFalse(plan.endpoints.contains(LibrusEndpoint.apiTextGradeCategories))
        XCTAssertFalse(plan.endpoints.contains(LibrusEndpoint.apiPushConfig))
        XCTAssertEqual(plan.methods[LibrusEndpoint.apiMe], .api)
        XCTAssertEqual(plan.methods[LibrusEndpoint.synergiaHomework], .synergia)
        XCTAssertEqual(plan.methods[LibrusEndpoint.messagesSent], .messages)
        XCTAssertEqual(plan.loginMethods, [.portal, .api, .synergia, .messages])
    }

    func testEndpointChooserTimers() {
        let data = F.syncData()
        let now = currentTimeMillis()
        data.endpointTimers[LibrusEndpoint.apiUsers] = EndpointTimer(profileId: 1, endpointId: LibrusEndpoint.apiUsers,
                                                                     lastSync: now, nextSync: now + 3_600_000)
        data.endpointTimers[LibrusEndpoint.apiSubjects] = EndpointTimer(profileId: 1, endpointId: LibrusEndpoint.apiSubjects,
                                                                        lastSync: now, nextSync: now - 1000)
        data.endpointTimers[LibrusEndpoint.synergiaHomework] = EndpointTimer(
            profileId: 1, endpointId: LibrusEndpoint.synergiaHomework, lastSync: now, nextSync: now + 3_600_000,
            featureType: .homework)
        // numerek na dziś już jest — nie pobieramy
        data.luckyNumbers = [LuckyNumber(profileId: 1, date: .today, number: 7)]
        let ctx = LibrusContext(data)

        let all = ctx.prepare(features: [])
        XCTAssertFalse(all.endpoints.contains(LibrusEndpoint.apiUsers))
        XCTAssertTrue(all.endpoints.contains(LibrusEndpoint.apiSubjects))
        XCTAssertFalse(all.endpoints.contains(LibrusEndpoint.synergiaHomework))
        XCTAssertFalse(all.endpoints.contains(LibrusEndpoint.apiLuckyNumber))
        XCTAssertFalse(all.loginMethods.contains(.portal))

        // jedna funkcja — wymuszenie mimo licznika
        let homework = ctx.prepare(features: [.homework])
        XCTAssertTrue(homework.endpoints.contains(LibrusEndpoint.synergiaHomework))
        XCTAssertFalse(homework.endpoints.contains(LibrusEndpoint.apiNormalGrades))
        XCTAssertTrue(homework.endpoints.contains(LibrusEndpoint.apiLessons)) // zawsze potrzebne
        XCTAssertEqual(homework.loginMethods, [.api, .synergia])
    }

    // MARK: Pierwsze logowanie

    func testFirstLoginPortalAccounts() throws {
        let data = F.syncData(mode: .librusEmail, withProfile: false)
        let ctx = LibrusContext(data)
        let profiles = try ctx.profilesFromPortalAccounts(F.json(F.portalAccounts))
        XCTAssertEqual(profiles.count, 2)
        XCTAssertEqual(profiles.map(\.id), [10, 11])
        XCTAssertEqual(profiles[0].studentNameLong, "Jan Kowalski")
        XCTAssertEqual(profiles[0].studentNameShort, "Jan K.")
        XCTAssertEqual(profiles[0].accountName, "Jan Kowalski")
        XCTAssertEqual(profiles[0].subname, "jan@example.com")
        XCTAssertNil(profiles[1].accountName)
        XCTAssertEqual(profiles[1].studentNameLong, "Anna Nowak")
        XCTAssertEqual(profiles[0].getStudentData("accountLogin"), "1234567u")
        XCTAssertEqual(profiles[0].getStudentData("accountToken"), "token-a")
        XCTAssertEqual(profiles[0].getStudentData("accountTokenTime", default: Int64(0)), 1_725_300_000 + 86400)
        XCTAssertEqual(profiles[1].getStudentData("accountId", default: 0), 1002)

        XCTAssertEqual(try ctx.profilesFromPortalAccounts(F.json(#"{"accounts":[]}"#)).count, 0)
        XCTAssertThrowsError(try ctx.profilesFromPortalAccounts(F.json(#"{"accounts":[{"id":1,"state":"requiring_an_action"}]}"#))) {
            XCTAssertEqual(($0 as? ApiError)?.code, .librusPortalSynergiaDisconnected)
        }
        XCTAssertThrowsError(try ctx.profilesFromPortalAccounts(F.json(#"{"accounts":[{"id":1,"state":"need-activation"}]}"#))) {
            XCTAssertEqual(($0 as? ApiError)?.code, .librusPortalNotActivated)
        }
    }

    func testFirstLoginFromMe() throws {
        let data = F.syncData(mode: .librusSynergia, withProfile: false)
        let ctx = LibrusContext(data)
        try ctx.applyApiToken(F.response(200, #"{"access_token":"api","refresh_token":"ref","expires_in":100}"#), tag: "t")
        let profile = ctx.profileFromMe(F.json(F.me))
        XCTAssertEqual(profile.studentNameLong, "Jan Kowalski")
        XCTAssertEqual(profile.accountName, "Anna Kowalska")
        XCTAssertEqual(profile.subname, "1234567")
        XCTAssertEqual(profile.getStudentData("accountLogin"), "1234567u")
        XCTAssertEqual(profile.getStudentData("accountToken"), "api")
        XCTAssertEqual(profile.getStudentData("accountRefreshToken"), "ref")
        XCTAssertEqual(profile.getStudentData("accountId", default: 0), 555)
        XCTAssertTrue(profile.getStudentData("isPremium", default: false))
        XCTAssertNil(profile.getStudentData("accountPassword"))
    }

    // MARK: Narzędzia

    func testUtilities() {
        XCTAssertEqual(LibrusUtil.crc16(""), 0xFFFF + 32768)
        XCTAssertEqual(LibrusUtil.swapFirstLast("Nowak Maria"), "Maria Nowak")
        XCTAssertEqual(LibrusUtil.shortName("Jan Kowalski"), "Jan K.")
        XCTAssertEqual(LibrusUtil.firstLetters("Szkoła Podstawowa nr 5"), "spn5")
        XCTAssertEqual(LibrusUtil.formatNumber(1.5), "1,5")
        XCTAssertEqual(LibrusUtil.formatNumber(10), "10")
        XCTAssertEqual(LibrusUtil.unixDate(F.response(200, "")), 1_725_271_200)
        XCTAssertEqual(LibrusContext.classroomName(name: "Sala gimnastyczna", symbol: "SG"), "SG Sala gimnastyczna")
        XCTAssertEqual(LibrusContext.classroomName(name: "Pracownia 12", symbol: "12"), "Pracownia 12")
        XCTAssertEqual(LibrusContext.classroomName(name: "chemia", symbol: "chemia"), "chemia")
    }
}
