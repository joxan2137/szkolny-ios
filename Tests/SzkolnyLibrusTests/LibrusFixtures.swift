//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Przykładowe odpowiedzi serwerów Librusa (API, Synergia, moduł wiadomości) zbudowane na podstawie
// formatów parsowanych przez aplikację na Androida — dane fikcyjne.
//

import Foundation
@testable import SzkolnyKit
@testable import SzkolnyLibrus

enum LibrusFixtures {
    static func syncData(mode: LoginMode = .librusSynergia, empty: Bool = false, existing: ProfileData? = nil,
                         arguments: JSON? = nil, withProfile: Bool = true, loginData: JSONDict? = nil) -> SyncData {
        var profile = Profile(id: 1, loginStoreId: 1, loginStoreType: .librus, name: "Jan Kowalski",
                              studentNameLong: "Jan Kowalski", studentNameShort: "Jan K.")
        profile.empty = empty
        profile.dateSemester1Start = SDate(2024, 9, 2)
        profile.dateSemester2Start = SDate(2025, 1, 27)
        profile.dateYearEnd = SDate(2025, 6, 27)
        profile.putStudentData("accountLogin", "1234567u")
        let defaultLogin: JSONDict
        switch mode {
        case .librusEmail: defaultLogin = ["email": "jan@example.com", "password": "haslo"]
        case .librusJst: defaultLogin = ["accountCode": "ABC123", "accountPin": "1234"]
        default: defaultLogin = ["accountLogin": "1234567u", "accountPassword": "haslo"]
        }
        let loginStore = LoginStore(id: 10, type: .librus, mode: mode, data: loginData ?? defaultLogin)
        return SyncData(profile: withProfile ? profile : nil, loginStore: loginStore, http: HTTPClient(),
                        existing: existing, arguments: arguments)
    }

    static func json(_ s: String) -> JSON { try! JSON.parse(s) }

    static func response(_ status: Int, _ body: String, date: String? = "Mon, 02 Sep 2024 10:00:00 GMT") -> HTTPResponse {
        var headers: [String: String] = ["content-type": "application/json"]
        if let date { headers["date"] = date }
        return HTTPResponse(status: status, headers: headers, body: Data(body.utf8), url: URL(string: "https://api.librus.pl/")!)
    }

    // MARK: - API

    static let me = """
    {"Me":{"Account":{"Id":555,"UserId":321,"FirstName":"Anna","LastName":"KOWALSKA","Email":"anna@example.com",
    "GroupId":5,"IsActive":true,"Login":"1234567","IsPremium":false,"IsPremiumDemo":true},
    "User":{"FirstName":"jan","LastName":"kowalski"},"Class":{"Id":77}}}
    """

    static let schools = """
    {"School":{"Id":1234,"Name":"Szkoła Podstawowa nr 5 im. Jana Pawła","Town":"Warszawa",
    "LessonsRange":[{"From":null,"To":null},{"From":"08:00","To":"08:45"},{"From":"08:55","To":"09:40"},{"From":"09:50","To":"10:35"}]}}
    """

    static let classes = """
    {"Class":{"Id":77,"Number":7,"Symbol":"b","BeginSchoolYear":"2024-09-02","EndFirstSemester":"2025-01-26",
    "EndSchoolYear":"2025-06-27","Unit":{"Id":12},"ClassTutor":{"Id":10}}}
    """

    static let virtualClasses = """
    {"VirtualClasses":[{"Id":901,"Name":"7b - j. angielski gr. 1","Teacher":{"Id":11}},{"Id":902,"Name":"religia"}]}
    """

    static let units = """
    {"Units":[{"Id":11},{"Id":12,"BehaviourGradesSettings":{"StartPoints":{"Semester1":100}},
    "GradesSettings":{"PointGradesEnabled":false,"DescriptiveGradesEnabled":true}}]}
    """

    static let users = """
    {"Users":[{"Id":10,"FirstName":"MARIA","LastName":"nowak","IsSchoolAdministrator":false,"IsPedagogue":false},
    {"Id":11,"FirstName":"Piotr","LastName":"Wiśniewski","IsPedagogue":true},
    {"Id":12,"FirstName":"Ewa","LastName":"Zając","IsSchoolAdministrator":true}]}
    """

    static let subjects = """
    {"Subjects":[{"Id":100,"Name":"Matematyka","Short":"mat"},{"Id":101,"Name":"Język polski","Short":"pol"},
    {"Id":102,"Name":"Historia","Short":"his"}]}
    """

    static let classrooms = """
    {"Classrooms":[{"Id":1,"Name":"Sala gimnastyczna","Symbol":"SG"},{"Id":2,"Name":"Pracownia 12","Symbol":"12"},
    {"Id":3,"Name":"chemia","Symbol":"chemia"}]}
    """

    static let lessons = """
    {"Lessons":[{"Id":5001,"Teacher":{"Id":10},"Subject":{"Id":100},"Class":{"Id":77}},
    {"Id":5002,"Teacher":{"Id":11},"Subject":{"Id":101}},{"Id":5003,"Subject":{"Id":102}}]}
    """

    static func timetable(_ monday: SDate) -> String {
        let tue = monday.adding(days: 1)
        let wed = monday.adding(days: 2)
        return """
        {"Timetable":{
        "\(monday.stringYmd)":[[],[{"LessonNo":"1","HourFrom":"08:00","HourTo":"08:45","Subject":{"Id":"100"},
            "Teacher":{"Id":"10"},"Classroom":{"Id":"2"},"Class":{"Id":"77"},"IsSubstitutionClass":false,"IsCanceled":false}],
            [{"LessonNo":"2","HourFrom":"08:55","HourTo":"09:40","Subject":{"Id":"101"},"Teacher":{"Id":"11"},
            "IsSubstitutionClass":false,"IsCanceled":true}]],
        "\(tue.stringYmd)":[[{"LessonNo":"1","HourFrom":"08:00","HourTo":"08:45","Subject":{"Id":"102"},"Teacher":{"Id":"12"},
            "Classroom":{"Id":"1"},"VirtualClass":{"Id":"901"},"IsSubstitutionClass":true,"IsCanceled":false,
            "OrgDate":"\(tue.stringYmd)","OrgLessonNo":"1","OrgHourFrom":"08:00","OrgHourTo":"08:45",
            "OrgSubject":{"Id":"100"},"OrgTeacher":{"Id":"10"},"OrgClassroom":{"Id":"2"}}],
            [{"LessonNo":"3","HourFrom":"09:50","HourTo":"10:35","Subject":{"Id":"100"},"Teacher":{"Id":"10"},
            "IsSubstitutionClass":true,"IsCanceled":true,"NewDate":"\(wed.stringYmd)","NewLessonNo":"1",
            "NewHourFrom":"08:00","NewHourTo":"08:45","NewSubject":{"Id":"100"},"NewTeacher":{"Id":"10"},"NewClassroom":{"Id":"3"}}]],
        "\(wed.stringYmd)":[]
        }}
        """
    }

    static let gradeCategories = """
    {"Categories":[{"Id":1,"Name":"Sprawdzian ","Weight":3,"CountToTheAverage":true,"Color":{"Id":2}},
    {"Id":2,"Name":"Aktywność","Weight":1,"CountToTheAverage":false},
    {"Id":3,"Name":"Kartkówka","Weight":2,"CountToTheAverage":true,"Color":{"Id":99}}]}
    """

    static let gradeComments = """
    {"Comments":[{"Id":40,"Text":"  Bardzo   dobrze  "},{"Id":41}]}
    """

    static let grades = """
    {"Grades":[
    {"Id":1001,"Grade":"4+","Semester":1,"Category":{"Id":1},"AddedBy":{"Id":10},"Subject":{"Id":100},
     "AddDate":"2024-10-01 10:00:00","IsConstituent":true,"Comments":[{"Id":40}]},
    {"Id":1002,"Grade":"nb","Semester":1,"Category":{"Id":1},"AddedBy":{"Id":10},"Subject":{"Id":100},
     "AddDate":"2024-10-02 10:00:00","IsConstituent":true},
    {"Id":1003,"Grade":"5","Semester":1,"Category":{"Id":1},"AddedBy":{"Id":10},"Subject":{"Id":100},
     "AddDate":"2024-10-09 10:00:00","IsConstituent":true,"Improvement":{"Id":1002}},
    {"Id":1004,"Grade":"np","Semester":1,"Category":{"Id":3},"AddedBy":{"Id":10},"Subject":{"Id":100},
     "AddDate":"2024-10-10 10:00:00","IsConstituent":true},
    {"Id":1005,"Grade":"4","Semester":1,"Category":{"Id":2},"Subject":{"Id":101},"AddDate":"2025-01-10 10:00:00",
     "IsConstituent":false,"IsSemesterProposition":true},
    {"Id":1006,"Grade":"5","Semester":2,"Category":{"Id":2},"Subject":{"Id":101},"AddDate":"2025-06-10 10:00:00",
     "IsConstituent":false,"IsFinal":true},
    {"Id":1007,"Grade":"3","Category":{"Id":2}}
    ]}
    """

    static let pointGradeCategories = """
    {"Categories":[{"Id":7,"Name":"Test punktowy","Weight":2,"ValueFrom":0,"ValueTo":20,"Color":{"Id":5}}]}
    """

    static let pointGrades = """
    {"Grades":[{"Id":3001,"Grade":"15/20","GradeValue":15,"Semester":1,"Category":{"Id":7},"AddedBy":{"Id":10},
    "Subject":{"Id":100},"AddDate":"2024-11-01 08:00:00"},{"Id":3002,"Grade":"1","Semester":1}]}
    """

    static let behaviourCategories = """
    {"Categories":[{"Id":20,"Name":"Pomoc kolegom","ValueFrom":5,"ValueTo":20}]}
    """

    static let behaviourComments = """
    {"Comments":[{"Id":60,"Text":"pomoc na lekcji"}]}
    """

    static let behaviourGrades = """
    {"Grades":[
    {"Id":4001,"Value":10,"Semester":1,"AddedBy":{"Id":10},"AddDate":"2024-10-05 09:00:00","Category":{"Id":20},
     "Comments":[{"Id":60}]},
    {"Id":4002,"Value":-5.5,"Semester":1,"AddDate":"2024-10-06 09:00:00","Text":"Spóźnienie"},
    {"Id":4003,"BehaviourGrade":{"Id":2},"Semester":1,"AddDate":"2025-01-20 09:00:00"},
    {"Id":4004,"ShortName":"x","Semester":2,"Category":{"Id":20}},
    {"Id":4005,"Semester":2}
    ]}
    """

    static let descriptiveSkills = """
    {"Skills":[{"Id":70,"Name":"Czytanie ze zrozumieniem","Color":{"Id":3}}]}
    """

    static let baseTextGrades = """
    {"Grades":[{"Id":5001,"Grade":"Uczeń czyta płynnie.","Semester":1,"Skill":{"Id":70},"AddedBy":{"Id":10},
    "Subject":{"Id":101},"AddDate":"2024-12-01 12:00:00"},
    {"Id":5002,"Grade":"Ocena tekstowa","Semester":1,"Category":{"Id":1},"AddedBy":{"Id":10},"Subject":{"Id":100},
    "AddDate":"2024-12-02 12:00:00"}]}
    """

    static let descriptiveGrades = """
    {"Grades":[{"Id":6001,"Map":"bdb","RealGradeValue":"bardzo dobrze","Phrase":"Brawo","Semester":1,"Skill":{"Id":70},
    "AddedBy":{"Id":10},"Subject":{"Id":101},"AddDate":"2024-12-05 12:00:00"}]}
    """

    static let eventTypes = """
    {"Categories":[{"Id":30,"Name":"sprawdzian","Color":{"Id":10}},{"Id":31,"Name":"wycieczka"}]}
    """

    static func events(_ date: SDate) -> String {
        """
        {"HomeWorks":[{"Id":801,"Content":"  Sprawdzian z ułamków  ","Date":"\(date.stringYmd)","Category":{"Id":30},
        "LessonNo":"2","TimeFrom":"11:00:00","CreatedBy":{"Id":10},"Subject":{"Id":100},"Class":{"Id":77},
        "AddDate":"2024-09-10 12:00:00"},
        {"Id":802,"Content":"Wycieczka","Date":"\(date.stringYmd)","Category":{"Id":31},"TimeFrom":"07:30",
        "onlineLessonUrl":{"text":"Spotkanie","url":"https://example.com/meet"}}]}
        """
    }

    static let ptMeetings = """
    {"ParentTeacherConferences":[{"Id":900,"Topic":"Wywiadówka","Date":"2025-03-10","Time":"17:00:00","Teacher":{"Id":10}},
    {"Id":901,"Topic":"Zebranie","Date":"2025-04-10","Time":"00:00:00"}]}
    """

    static let teacherFreeDays = """
    {"TeacherFreeDays":[{"Id":950,"Teacher":{"Id":11},"DateFrom":"2025-03-01","DateTo":"2025-03-03","TimeFrom":"08:00:00"},
    {"Id":951,"DateFrom":"2025-03-01","DateTo":"2025-03-03"}]}
    """

    static func luckyNumber(_ date: SDate) -> String {
        """
        {"LuckyNumber":{"LuckyNumber":13,"LuckyNumberDay":"\(date.stringYmd)"}}
        """
    }

    static let noticeTypes = """
    {"Categories":[{"Id":1,"CategoryName":"Zachowanie na lekcji"}]}
    """

    static let notices = """
    {"Notes":[{"Id":11,"Text":"Przeszkadzał","Category":{"Id":1},"Teacher":{"Id":10},"Date":"2024-10-01","Positive":0},
    {"Id":12,"Text":"Pomógł","Date":"2025-03-01","Positive":1},{"Id":13,"Text":"Info","Date":"2025-03-02","Positive":2}]}
    """

    static let attendanceTypes = """
    {"Types":[{"Id":1,"Name":"Nieobecność","Short":"nb","Standard":true,"ColorRGB":"FF0000"},
    {"Id":2,"Name":"Spóźnienie","Short":"sp","Standard":true},
    {"Id":3,"Name":"Nieobecność uspr.","Short":"u","Standard":true},
    {"Id":4,"Name":"Zwolnienie","Short":"zw","Standard":true},
    {"Id":100,"Name":"Obecność","Short":"ob","Standard":true},
    {"Id":200,"Name":"Wycieczka","Short":"wy","Standard":false,"StandardType":{"Id":100},"ColorRGB":"00ff00"},
    {"Id":201,"Name":"Zwolniony (zawody)","Short":"zz","Standard":false,"StandardType":{"Id":4}}]}
    """

    static let attendances = """
    {"Attendances":[
    {"Id":"t123","Lesson":{"Id":5001},"LessonNo":1,"Date":"2024-10-01","Semester":1,"Type":{"Id":1},"AddDate":"2024-10-01 09:00:00"},
    {"Id":"124","Lesson":{"Id":5002},"LessonNo":2,"Date":"2024-10-01","Semester":1,"Type":{"Id":100},"AddedBy":{"Id":12},
     "AddDate":"2024-10-01 10:00:00"},
    {"Id":"125","LessonNo":3,"Date":"2024-10-01","Semester":1,"Type":{"Id":200},"AddDate":"2024-10-01 11:00:00"},
    {"Id":"126","LessonNo":3,"Date":"2024-10-01","Semester":1,"Type":{"Id":999},"AddDate":"2024-10-01 11:00:00"},
    {"Id":"127","LessonNo":3,"Date":"2024-10-01","Semester":1,"Type":{"Id":1}}
    ]}
    """

    static let announcements = """
    {"SchoolNotices":[{"Id":"ab12cd","Subject":"Dzień otwarty","Content":"Zapraszamy","StartDate":"2025-03-01",
    "EndDate":"2025-03-10","AddedBy":{"Id":12},"CreationDate":"2025-02-28 12:00:00","WasRead":true},
    {"Id":"ef34","Subject":"Wycieczka","Content":"Zbiórka o 7","StartDate":"2025-03-02","EndDate":"2025-03-03","WasRead":false}]}
    """

    // MARK: - Synergia (HTML)

    static let synergiaInfo = """
    <html><body><table class="form"><tbody>
    <tr><th>Uczeń</th><td>Jan Kowalski</td></tr>
    <tr><th>Klasa</th><td>7b</td></tr>
    <tr><th>Nr w dzienniku</th><td> 15 </td></tr>
    </tbody></table></body></html>
    """

    static func synergiaHomework(_ date: SDate) -> String {
        """
        <html><body><div>jesteś zalogowany</div><table class="decorated myHomeworkTable"><thead><tr><td>x</td></tr></thead><tbody>
        <tr><td>Matematyka</td><td>Maria Nowak</td><td>Zadania 1-5 str. 20</td><td>Zadanie</td><td>2024-09-10</td><td></td>
        <td>\(date.stringYmd)</td><td></td><td></td><td><input type="button" onclick="otworz_w_nowym_oknie('/moje_zadania/podglad/4321','o',650,600);" /></td></tr>
        <tr><td>Fizyka</td><td>Ktoś Inny</td><td>Bez id</td><td></td><td>2024-09-10</td><td></td><td>\(date.stringYmd)</td><td></td><td></td><td></td></tr>
        </tbody></table></body></html>
        """
    }

    static let synergiaHomeworkDetails = """
    <html><body><div>jesteś zalogowany</div><table class="decorated"><tbody>
    <tr><td>Nauczyciel</td><td>Maria Nowak</td></tr>
    <tr><td>Temat</td><td>Zadania z ułamków</td></tr>
    <tr><td>Kategoria</td><td>Zadanie</td></tr>
    <tr><td>Data udostępnienia</td><td>2024-09-10</td></tr>
    <tr><td>Termin</td><td>2024-09-20</td></tr>
    <tr><td>Treść</td><td>Rozwiąż zadania 1-5.<br/>Pokaż obliczenia &amp; wynik.</td></tr>
    <tr><td>Załączniki</td><td><a href="/homework/downloadFile/777">karta.pdf</a> <a href="/x/abc">zły</a></td></tr>
    </tbody></table></body></html>
    """

    static let synergiaMessages = """
    <html><body><div>jesteś zalogowany</div><table class="decorated stretch"><tbody>
    <tr><td><input type="checkbox"/></td><td><img src="/assets/img/attachment.png"/></td>
    <td style="font-weight: bold;">Nowak Maria (Nauczyciel)</td>
    <td><a href="/wiadomosci/1/5/9001/f0">Spotkanie</a></td><td>2024-10-01 12:30:00</td></tr>
    <tr><td><input type="checkbox"/></td><td></td><td>Zając Ewa</td>
    <td><a href="/wiadomosci/1/5/9002/f0">Info</a></td><td>2024-10-02 08:00:00</td></tr>
    </tbody></table></body></html>
    """

    static let synergiaMessageReceived = """
    <html><body><div>jesteś zalogowany</div><table class="container-message"><tr><td>menu</td><td>
    <div class="header">Wiadomość</div>
    <div class="details"><table><tr><td class="left">Nowak Maria [Nauczyciel]</td></tr></table></div>
    <div class="container-message-content">Dzień dobry,<br>zapraszam.</div>
    <table><tr><td>Plik</td></tr><tr><td> plan.pdf </td><td><img onclick="otworz_w_nowym_oknie('\\/wiadomosci\\/pobierz_zalacznik\\/9001\\/555&quot;,'o')"/></td></tr></table>
    <div><span class="left">2024-10-01 13:00:00</span></div>
    </td></tr></table></body></html>
    """

    static let synergiaMessageSent = """
    <html><body><div>jesteś zalogowany</div><table class="container-message"><tr><td>menu</td><td>
    <div class="header">Wiadomość</div>
    <div class="details"><table><tr><td class="left">Kowalski Jan</td></tr></table></div>
    <div class="container-message-content">Pytanie o zadanie</div>
    <table><tr><th>Odbiorca</th><th>Przeczytana</th></tr>
    <tr><td>Zając Ewa (Administrator)</td><td>2024-10-03 09:00:00</td></tr>
    <tr><td>Nowak Maria</td><td>NIE</td></tr></table>
    </td></tr></table></body></html>
    """

    // MARK: - Moduł wiadomości (XML)

    static let messagesInbox = """
    <?xml version="1.0" encoding="UTF-8"?>
    <response><GetList><data>
    <ArrayItem><messageId>9001</messageId><topic> Spotkanie </topic><readDate>2024-10-01 13:00:00</readDate>
    <sendDate>2024-10-01 12:30:00</sendDate><senderFirstName>MARIA</senderFirstName><senderLastName>nowak</senderLastName>
    <isAnyFileAttached>1</isAnyFileAttached></ArrayItem>
    <ArrayItem><messageId>9002</messageId><topic>Info</topic><readDate></readDate><sendDate>2024-10-02 08:00:00</sendDate>
    <senderFirstName>Tomasz</senderFirstName><senderLastName>Nieznany</senderLastName><isAnyFileAttached>0</isAnyFileAttached></ArrayItem>
    </data></GetList></response>
    """

    static let messagesOutbox = """
    <response><GetList><data>
    <ArrayItem><messageId>9100</messageId><topic>Pytanie</topic><sendDate>2024-10-03 08:00:00</sendDate>
    <receiverFirstName>Ewa</receiverFirstName><receiverLastName>Zając</receiverLastName></ArrayItem>
    </data></GetList></response>
    """

    static func getMessage(body: String, received: Bool) -> String {
        let b64 = Data(body.utf8).base64EncodedString()
        if received {
            return """
            <response><GetMessage><data><messageId>9001</messageId><topic>Spotkanie</topic>
            <Message>\(b64)</Message><senderId>u10</senderId><senderGroupId>9</senderGroupId><userClass>7b</userClass>
            <readDate>2024-10-01 13:00:00</readDate>
            <attachments><ArrayItem><id>555</id><filename>plan.pdf</filename></ArrayItem>
            <ArrayItem><id>556</id><filename>lista &amp; zgody.docx</filename></ArrayItem></attachments>
            </data></GetMessage></response>
            """
        }
        return """
        <response><GetMessage><data><messageId>9100</messageId><Message>\(b64)</Message>
        <receivers><ArrayItem><firstName>EWA</firstName><lastName>zając</lastName><receiverId>u12</receiverId>
        <readed>2024-10-03 09:00:00</readed></ArrayItem>
        <ArrayItem><firstName>Obcy</firstName><lastName>Człowiek</lastName><receiverId>u99</receiverId><readed></readed></ArrayItem>
        </receivers></data></GetMessage></response>
        """
    }

    static let recipientTypes = """
    <response><GetTypes><data><list>
    <ArrayItem><id>teachers</id><name>Nauczyciele</name></ArrayItem>
    <ArrayItem><id>contactsGroups</id><name>Grupy</name></ArrayItem>
    <ArrayItem><id>parentsCouncil</id><name>Rada rodziców</name></ArrayItem>
    <ArrayItem><id>sadmin</id><name>Pomoc</name></ArrayItem>
    </list></data></GetTypes></response>
    """

    static let recipientsTeachers = """
    <response><GetListForType><data>
    <ArrayItem><id>10</id><label>Nowak Maria</label></ArrayItem>
    <ArrayItem><id>13</id><label>Lewandowski Adam</label></ArrayItem>
    </data></GetListForType></response>
    """

    static let recipientsCouncil = """
    <response><GetListForType><data>
    <ArrayItem><label>Klasa 7b</label><list><ArrayItem><id>20</id><label>Kowalczyk Jan - przewodniczący</label></ArrayItem></list></ArrayItem>
    </data></GetListForType></response>
    """

    static let recipientsSadmin = """
    <response><GetListForType><data><ArrayItem><id>2</id><label>Pomoc Techniczna</label></ArrayItem></data></GetListForType></response>
    """

    // MARK: - Portal

    static let portalLoginPage = """
    <html><head><meta name="csrf-token" content="AbC123+/=_-xyz"></head><body>
    <form method="POST" action="https://portal.librus.pl/konto-librus/login/action" class="login">
    <input type="hidden" name="_token" value="tok&amp;en">
    <input type="email" name="email" value="">
    <input type="hidden" name="client" value="dru">
    </form></body></html>
    """

    static let portalCaptchaPage = """
    <html><body><form><div class="g-recaptcha" data-sitekey="6Lc-site-key"></div>
    <p>Potwierdź, że nie jesteś robotem</p></form></body></html>
    """

    static let portalAccounts = """
    {"lastModification":1725300000,"accounts":[
    {"id":1001,"login":"1234567u","accessToken":"token-a","studentName":"JAN KOWALSKI","group":"parent","state":"active"},
    {"id":1002,"login":"7654321u","accessToken":"token-b","studentName":"anna nowak","group":"student"},
    {"id":1003,"studentName":"Bez Tokenu"}
    ]}
    """
}
