//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Dane testowe: zawartość pola `Envelope` odpowiedzi API Hebe (format jak w aplikacji Dzienniczek+;
// dane fikcyjne). Zapisane w kodzie, bo cel testów nie ma zasobów w `Package.swift`.
//

import Foundation

enum HebeFixtures {
    // MARK: register/hebe — uczniowie konta rodzica (dwoje dzieci)

    static func students(currentSemester: Int = 1) -> String {
        """
        [
          {
            "TopLevelPartition": "powiatwulkanowy",
            "Partition": "powiatwulkanowy-000088",
            "ClassDisplay": "3Ti",
            "InfoDisplay": "Jan Kowalski 3Ti",
            "FullSync": false,
            "SenderEntry": {"Address": "Maria Kowalska - R - (Jan Kowalski) - (ZSE)", "AddressHash": "ab12cd", "Initials": "MK", "LoginId": 1001},
            "Login": {"Id": 1001, "FirstName": "Maria", "Surname": "Kowalska", "DisplayName": "Maria Kowalska", "LoginRole": "Opiekun", "Value": "maria@example.com"},
            "Unit": {"Id": 2, "Symbol": "000088", "Short": "ZS", "Name": "Zespół Szkół nr 1", "DisplayName": "ZS nr 1", "RestURL": "https://lekcjaplus.vulcan.net.pl/powiatwulkanowy/000088/api"},
            "ConstituentUnit": {"Id": 3, "Short": "ZSE", "Name": "Technikum Elektroniczne", "Address": "ul. Szkolna 1"},
            "Pupil": {"Id": 1234, "LoginId": 2001, "FirstName": "Jan", "SecondName": "", "Surname": "Kowalski", "Sex": true},
            "Periods": [
              {"Id": 90, "Level": 2, "Number": 2, "Current": false, "Last": true, "Start": {"Date": "2026-02-01"}, "End": {"Date": "2026-06-26"}},
              {"Id": 101, "Level": 3, "Number": 1, "Current": \(currentSemester == 1), "Last": false, "Start": {"Date": "2026-09-01", "Timestamp": 1788213600000}, "End": {"Date": "2027-01-31"}},
              {"Id": 102, "Level": 3, "Number": 2, "Current": \(currentSemester == 2), "Last": true, "Start": {"Date": "2027-02-01"}, "End": {"Date": "2027-06-25"}}
            ],
            "Constraints": null,
            "State": 0,
            "Context": "Uczen"
          },
          {
            "TopLevelPartition": "powiatwulkanowy",
            "Partition": "powiatwulkanowy-000088",
            "ClassDisplay": "1A",
            "SenderEntry": {"Address": "Maria Kowalska - R - (Anna Kowalska) - (ZSE)", "AddressHash": "ef34gh", "LoginId": 1001},
            "Login": {"Id": 1001, "FirstName": "Maria", "Surname": "Kowalska", "DisplayName": "Maria Kowalska", "LoginRole": "Opiekun", "Value": "maria@example.com"},
            "Unit": {"Id": 2, "Symbol": "000088", "Short": "ZS", "Name": "Zespół Szkół nr 1"},
            "ConstituentUnit": {"Id": 4, "Short": "LO", "Name": "Liceum Ogólnokształcące"},
            "Pupil": {"Id": 1235, "LoginId": 2002, "FirstName": "Anna", "Surname": "Kowalska", "Sex": false},
            "Periods": [
              {"Id": 201, "Level": 1, "Number": 1, "Current": true, "Start": {"Date": "2026-09-01"}, "End": {"Date": "2027-01-31"}},
              {"Id": 202, "Level": 1, "Number": 2, "Current": false, "Start": {"Date": "2027-02-01"}, "End": {"Date": "2027-06-25"}}
            ],
            "Context": "Uczen"
          },
          {
            "ClassDisplay": "2B",
            "Login": {"Id": 1001, "LoginRole": "Opiekun"},
            "Unit": {"Id": 2, "Symbol": "000088"},
            "ConstituentUnit": {"Id": 4, "Short": "LO"},
            "Pupil": {"Id": 1236, "FirstName": "Absolwent", "Surname": "Kowalski"},
            "Periods": []
          }
        ]
        """
    }

    // MARK: grade/byPupil

    static let grades = #"""
    [
      {
        "Id": 5001, "Key": "k1", "PupilId": 1234, "ContentRaw": "5", "Content": "5", "Comment": "", "Value": 5.0,
        "Numerator": null, "Denominator": null,
        "DateCreated": {"Timestamp": 1795176000000, "Date": "2026-11-20", "Time": "13:00:00"},
        "DateModify": {"Timestamp": 1795176000000, "Date": "2026-11-20", "Time": "13:00:00"},
        "Creator": {"Id": 77, "Name": "Anna", "Surname": "Nowak", "DisplayName": "Anna Nowak"},
        "Column": {
          "Id": 9, "Key": "c9", "PeriodId": 101, "Name": "Sprawdzian z funkcji", "Code": "S1", "Number": 1, "Weight": 3.0, "Color": 0,
          "Subject": {"Id": 11, "Key": "s11", "Kod": "mat", "Name": "Matematyka", "Position": 1},
          "Category": {"Id": 1, "Name": "Sprawdzian", "Code": "S"}
        }
      },
      {
        "Id": 5002, "Content": "", "Comment": "dobrze", "Value": null, "Numerator": 15.0, "Denominator": 20.0,
        "DateModify": {"Timestamp": 1795176000000},
        "Creator": {"Id": 77, "Name": "Anna", "Surname": "Nowak"},
        "Column": {
          "Id": 10, "PeriodId": 101, "Name": "Kartkówka", "Weight": 1.0, "Color": 1234567,
          "Subject": {"Id": 11, "Kod": "mat", "Name": "Matematyka"},
          "Category": {"Id": 2, "Name": "Kartkówka"}
        }
      },
      {
        "Id": 5003, "Content": "", "Comment": "nb", "Value": null,
        "DateModify": {"Timestamp": 1795176000000},
        "Creator": {"Id": 78, "Name": "Piotr", "Surname": "Zieliński"},
        "Column": {
          "Id": 11, "PeriodId": 101, "Name": "Odpowiedź", "Weight": 2.0, "Color": 0,
          "Subject": {"Id": 12, "Kod": "fiz", "Name": "Fizyka"},
          "Category": {"Id": 3, "Name": "Odpowiedź ustna"}
        }
      },
      {
        "Id": 5004, "Content": "3+", "Value": 3.5, "Numerator": 1.0, "Denominator": 0.0,
        "DateModify": {"Timestamp": 1795176000000},
        "Column": {"Id": 12, "PeriodId": 101, "Name": "", "Weight": 2.0, "Subject": {"Id": 12, "Name": "Fizyka"}}
      }
    ]
    """#

    static let gradesSemester2 = #"""
    [
      {
        "Id": 5100, "Content": "4", "Value": 4.0,
        "DateModify": {"Timestamp": 1804672800000},
        "Creator": {"Id": 77, "Name": "Anna", "Surname": "Nowak"},
        "Column": {"Id": 20, "PeriodId": 102, "Name": "Praca domowa", "Weight": 1.0, "Color": 0,
                   "Subject": {"Id": 11, "Kod": "mat", "Name": "Matematyka"}, "Category": {"Id": 4, "Name": "Praca domowa"}}
      }
    ]
    """#

    // MARK: grade/summary/byPupil

    static let gradeSummary = #"""
    [
      {"Id": 1, "PupilId": 1234, "PeriodId": 101, "Subject": {"Id": 11, "Kod": "mat", "Name": "Matematyka"},
       "Entry_1": "4", "Entry_2": "5", "Entry_3": null, "DateModify": {"Timestamp": 1796637600000}},
      {"Id": 2, "PupilId": 1234, "PeriodId": 101, "Subject": {"Id": 13, "Kod": "hist", "Name": "Historia"},
       "Entry_1": "3", "Entry_2": null, "DateModify": {"Timestamp": 1796637600000}}
    ]
    """#

    // MARK: schedule/byPupil, schedule/changes/byPupil (tydzień od 2026-12-07)

    static let timetable = #"""
    [
      {
        "Id": 1, "MergeChangeId": null, "Event": null, "Date": {"Date": "2026-12-07", "Timestamp": 1796598000000},
        "Room": {"Id": 1, "Code": "12"},
        "TimeSlot": {"Id": 1, "Start": "08:00", "End": "08:45", "Display": "08:00-08:45", "Position": 1},
        "Subject": {"Id": 11, "Key": "s11", "Name": "Matematyka", "Kod": "mat", "Position": 1},
        "TeacherPrimary": {"Id": 77, "Name": "Anna", "Surname": "Nowak", "DisplayName": "Anna Nowak"},
        "TeacherSecondary": null,
        "Clazz": {"Id": 50, "Key": "c50", "DisplayName": "3Ti", "Symbol": "3Ti"},
        "Distribution": null, "Pupil": null, "Visible": true, "Change": null, "Parent": null
      },
      {
        "Id": 2, "Date": {"Date": "2026-12-07"}, "Room": {"Code": "14"},
        "TimeSlot": {"Start": "08:55", "End": "09:40", "Position": 2},
        "Subject": {"Id": 12, "Name": "Fizyka", "Kod": "fiz"},
        "TeacherPrimary": {"Id": 78, "Name": "Piotr", "Surname": "Zieliński"},
        "Clazz": {"Id": 50, "DisplayName": "3Ti"},
        "Distribution": {"Id": 60, "Key": "d60", "Shortcut": "gr1", "Name": "Grupa 1"},
        "Visible": true, "Change": {"Id": 900, "Type": 1, "IsMerge": false, "Separation": false}
      },
      {
        "Id": 3, "Date": {"Date": "2026-12-08"}, "Room": {"Code": "12"},
        "TimeSlot": {"Start": "08:00", "End": "08:45", "Position": 1},
        "Subject": {"Id": 11, "Name": "Matematyka", "Kod": "mat"},
        "TeacherPrimary": {"Id": 77, "Name": "Anna", "Surname": "Nowak"},
        "Clazz": {"Id": 50, "DisplayName": "3Ti"},
        "Visible": true, "Change": {"Id": 901, "Type": 2}
      },
      {
        "Id": 4, "Date": {"Date": "2026-12-09"}, "Room": {"Code": "14"},
        "TimeSlot": {"Start": "09:50", "End": "10:35", "Position": 3},
        "Subject": {"Id": 12, "Name": "Fizyka", "Kod": "fiz"},
        "TeacherPrimary": {"Id": 78, "Name": "Piotr", "Surname": "Zieliński"},
        "Clazz": {"Id": 50, "DisplayName": "3Ti"},
        "Visible": true, "Change": {"Id": 902, "Type": 3}
      },
      {
        "Id": 5, "Date": {"Date": "2026-12-11"},
        "TimeSlot": {"Start": "08:00", "End": "08:45", "Position": 1},
        "Subject": {"Id": 11, "Name": "Matematyka"}, "Visible": false, "Change": null
      }
    ]
    """#

    static let timetableChanges = #"""
    [
      {"Id": 900, "UnitId": 2, "ScheduleId": 2, "LessonDate": {"Date": "2026-12-07"}, "Reason": "Choroba nauczyciela",
       "TimeSlot": null, "Room": null, "TeacherPrimary": null, "Subject": null, "Change": {"Id": 1, "Type": 1}},
      {"Id": 901, "LessonDate": {"Date": "2026-12-08"},
       "TimeSlot": {"Start": "08:00", "End": "08:45", "Position": 1}, "Room": {"Code": "5"},
       "TeacherPrimary": {"Id": 79, "Name": "Ewa", "Surname": "Wiśniewska"}, "Subject": null, "Change": {"Id": 2, "Type": 2}},
      {"Id": 902, "LessonDate": {"Date": "2026-12-10"},
       "TimeSlot": {"Start": "11:50", "End": "12:35", "Position": 5}, "Room": null,
       "TeacherPrimary": null, "Subject": null, "Change": {"Id": 3, "Type": 3}}
    ]
    """#

    // MARK: exam/byPupil

    static let exams = #"""
    [
      {"Id": 3001, "Key": "e1", "Type": "Sprawdzian", "TypeId": 1, "Content": " Funkcje kwadratowe ",
       "DateCreated": {"Timestamp": 1794735000000}, "DateModify": {"Timestamp": 1794735000000},
       "Deadline": {"Date": "2026-12-08", "Timestamp": 1796684400000},
       "Creator": {"Id": 77, "Name": "Anna", "Surname": "Nowak"},
       "Subject": {"Id": 11, "Kod": "mat", "Name": "Matematyka"}, "PupilId": 1234, "Didactics": null, "Distribution": null},
      {"Id": 3002, "Type": "Kartkówka", "Content": "Ruch jednostajny",
       "DateCreated": {"Timestamp": 1795176000000},
       "Deadline": {"Date": "2026-12-11"},
       "Creator": {"Id": 78, "Name": "Piotr", "Surname": "Zieliński"},
       "Subject": {"Id": 12, "Kod": "fiz", "Name": "Fizyka"},
       "Distribution": {"Id": 60, "Shortcut": "gr1", "Name": "Grupa 1"}},
      {"Id": 3003, "Type": "Praca klasowa", "Content": "Zeszłoroczny", "Deadline": {"Date": "2025-12-11"},
       "Subject": {"Id": 11, "Name": "Matematyka"}},
      {"Id": 3004, "Type": "Inne", "Content": "Projekt", "Deadline": {"Date": "2026-12-15"},
       "DateCreated": {"Timestamp": 1795176000000},
       "Subject": {"Id": 13, "Kod": "hist", "Name": "Historia"}}
    ]
    """#

    // MARK: homework/byPupil

    static let homework = #"""
    [
      {"Id": 1, "Key": "h1", "IdPupil": 1234, "IdHomework": 4001, "Content": "Zadania 1-5 str. 20\n",
       "IsAnswerRequired": false, "DateCreated": {"Timestamp": 1796112000000},
       "Deadline": {"Date": "2026-12-14"},
       "Creator": {"Id": 77, "Name": "Anna", "Surname": "Nowak"},
       "Subject": {"Id": 11, "Kod": "mat", "Name": "Matematyka"},
       "Attachments": [{"Name": "zadania.pdf", "Link": "https://1drv.ms/b/s!zadania"}, {"Name": "bez linku"}]},
      {"Id": 2, "IdHomework": 4002, "Content": "Referat", "DateCreated": {"Timestamp": 1796112000000},
       "Deadline": {"Date": "2026-12-16"}, "Subject": {"Id": 13, "Name": "Historia"}}
    ]
    """#

    // MARK: lesson/byPupil (frekwencja)

    static let attendance = #"""
    [
      {"Id": 6001, "LessonClassId": 1, "Day": {"Date": "2026-12-01"},
       "PresenceType": {"Id": 2, "Symbol": "nb", "Name": "nieobecność", "CategoryId": 2, "Position": 2,
                        "Presence": false, "Absence": true, "LegalAbsence": false, "Late": false, "AbsenceJustified": false, "Removable": true},
       "TimeSlot": {"Start": "09:50", "End": "10:35", "Position": 3},
       "TeacherPrimary": {"Id": 77, "Name": "Anna", "Surname": "Nowak"},
       "Subject": {"Id": 11, "Name": "Matematyka", "Kod": "mat"},
       "Topic": "Funkcje", "CalculatePresence": true, "DateModify": {"Timestamp": 1796112000000}},
      {"Id": 6002, "Day": {"Date": "2026-12-01"},
       "PresenceType": {"Id": 1, "Symbol": "●", "Name": "obecność", "CategoryId": 1,
                        "Presence": true, "Absence": false, "LegalAbsence": false, "Late": false, "AbsenceJustified": false},
       "TimeSlot": {"Start": "08:00", "End": "08:45", "Position": 1},
       "TeacherPrimary": {"Id": 77, "Name": "Anna", "Surname": "Nowak"},
       "Subject": {"Id": 11, "Name": "Matematyka"}, "DateModify": {"Timestamp": 1796112000000}},
      {"Id": 6003, "Day": {"Date": "2026-12-02"},
       "PresenceType": {"Id": 4, "Symbol": "sp", "Name": "spóźnienie", "CategoryId": 4,
                        "Presence": true, "Absence": false, "LegalAbsence": false, "Late": true, "AbsenceJustified": false},
       "TimeSlot": {"Start": "08:00", "End": "08:45", "Position": 1},
       "TeacherPrimary": {"Id": 80, "Name": "Marek", "Surname": "Lewandowski"},
       "Subject": {"Id": 14, "Name": "Chemia", "Kod": "chem"}, "DateModify": {"Timestamp": 1796112000000}},
      {"Id": 6004, "Day": {"Date": "2026-12-03"},
       "PresenceType": {"Id": 6, "Symbol": "zs", "Name": "nieobecny z przyczyn szkolnych", "CategoryId": 6,
                        "Presence": false, "Absence": false, "LegalAbsence": true, "Late": false, "AbsenceJustified": false},
       "TimeSlot": {"Start": "08:00", "End": "08:45", "Position": 1},
       "Subject": {"Id": 11, "Name": "Matematyka"}, "CalculatePresence": false, "DateModify": {"Timestamp": 1796112000000}},
      {"Id": 6005, "Day": {"Date": "2026-12-03"}, "PresenceType": null}
    ]
    """#

    // MARK: note/byPupil

    static let notices = #"""
    [
      {"Id": 7001, "Key": "n1", "IdPupil": 1234, "Positive": true, "DateValid": {"Date": "2026-11-20"},
       "DateModify": {"Timestamp": 1795176000000}, "Creator": {"Id": 77, "Name": "Anna", "Surname": "Nowak"},
       "Category": {"Id": 1, "Name": "Pochwała", "Type": null}, "Content": "Za udział w konkursie", "Points": 10.0},
      {"Id": 7002, "Positive": false, "DateValid": {"Date": "2026-11-21"}, "DateModify": {"Timestamp": 1795176000000},
       "Creator": {"Id": 78, "Name": "Piotr", "Surname": "Zieliński"}, "Category": null, "Content": "Spóźnienie na lekcję", "Points": null},
      {"Id": 7003, "Positive": false, "DateValid": {"Date": "2025-11-21"}, "Content": "Zeszłoroczna"}
    ]
    """#

    // MARK: school/lucky

    static let luckyNumber = #"{"Day": "2026-12-07", "Number": 13}"#

    // MARK: teacher/byPeriod

    static let teachers = #"""
    [
      {"Id": 1, "Name": "Anna", "Surname": "Nowak", "DisplayName": "Anna Nowak", "Position": 1, "Description": "Matematyka"},
      {"Id": 2, "Name": "Jerzy", "Surname": "Dyrektorski", "Position": 2, "Description": "Dyrektor"},
      {"Id": 3, "DisplayName": "Ewa Pedagogiczna", "Position": 3, "Description": "Pedagog"},
      {"Id": 4, "Name": "Bez", "Surname": "Opisu", "Description": ""},
      {"Id": 5, "Name": "Anna", "Surname": "Nowak", "Description": "Informatyka"}
    ]
    """#

    // MARK: addressbook (byPerson)

    static let addressbook = #"""
    [
      {"Id": "e-77", "LoginId": 77, "Name": "Anna", "Surname": "Nowak", "Initials": "AN",
       "Roles": [
         {"RoleName": "Nauczyciel", "RoleOrder": 1, "Address": "Nowak Anna - P - (ZSE)", "ConstituentUnitSymbol": "ZSE", "ClassSymbol": null},
         {"RoleName": "Wychowawca", "RoleOrder": 0, "Address": "Nowak Anna - P - (ZSE)", "ConstituentUnitSymbol": "ZSE", "ClassSymbol": "3Ti (ZSE)"}
       ]},
      {"Id": "c-501", "Name": "Jolanta", "Surname": "Kowalczyk",
       "Roles": [{"RoleName": "Rada rodziców", "RoleOrder": 3, "Address": "Kowalczyk Jolanta - przewodnicząca (ZSE)", "ConstituentUnitSymbol": "ZSE"}]},
      {"Id": "p-601", "Name": "Tomasz", "Surname": "Lis", "Roles": []},
      {"Id": "e-602", "Name": "Karol", "Surname": "Woźny",
       "Roles": [{"RoleName": "Pracownik", "RoleOrder": 2, "Address": "Woźny Karol - P - (ZSE)", "ConstituentUnitSymbol": "ZSE"}]},
      {"Id": "x", "Name": "Bez", "Surname": "Id"}
    ]
    """#

    // MARK: messagebox

    static let messageBoxes = #"""
    [
      {"Id": 1, "GlobalKey": "box-anna", "Name": "Maria Kowalska - R - (Anna Kowalska) - (ZSE)"},
      {"Id": 2, "GlobalKey": "box-jan", "Name": "Maria Kowalska - R - (Jan Kowalski) - (ZSE)"}
    ]
    """#

    // MARK: messagebox/addressbook

    static let addressbook2 = #"""
    [
      {"Id": "1", "GlobalKey": "t-77", "Name": "Anna Nowak - P - (ZSE)", "Group": "P"},
      {"Id": "2", "GlobalKey": "o-5", "Name": "Jolanta Kowalczyk - O - (ZSE)", "Group": "O"},
      {"Id": "3", "GlobalKey": "u-6", "Name": "Tomasz Lis - U - (ZSE)", "Group": "U"},
      {"Id": "4", "GlobalKey": "box-jan", "Name": "Maria Kowalska - R - (Jan Kowalski) - (ZSE)", "Group": "O"}
    ]
    """#

    // MARK: messagebox/message/byBox

    static let messageUuid1 = "6e1a3c0e-1111-4c4c-9a9a-000000000001"
    static let messageUuid2 = "6e1a3c0e-1111-4c4c-9a9a-000000000002"
    static let messageUuidSent = "6e1a3c0e-1111-4c4c-9a9a-000000000010"

    static let messagesInbox = #"""
    [
      {"Id": "6e1a3c0e-1111-4c4c-9a9a-000000000001", "GlobalKey": "gk-1", "ThreadKey": "tk-1", "Partition": "powiatwulkanowy-000088",
       "Subject": "Wycieczka", "Content": "Dzień dobry,\nzapraszam na wycieczkę.",
       "DateSent": {"Timestamp": 1794735000000, "Date": "2026-11-15", "Time": "10:30:00"}, "DateRead": null, "Status": 1,
       "Sender": {"Id": "s1", "GlobalKey": "t-77", "Name": "Anna Nowak - P - (ZSE)", "Group": "P", "Initials": "AN"},
       "Receiver": [{"Id": "r1", "GlobalKey": "box-jan", "Name": "Maria Kowalska - R - (Jan Kowalski) - (ZSE)", "Group": "O", "HasRead": null}],
       "Attachments": [{"Name": "plan.pdf", "Link": "https://1drv.ms/b/s!plan"}],
       "Importance": 0, "Withdrawn": false},
      {"Id": "6e1a3c0e-1111-4c4c-9a9a-000000000002", "GlobalKey": "gk-2", "ThreadKey": "tk-2",
       "Subject": "Przeczytana", "Content": "Treść",
       "DateSent": {"Timestamp": 1795176000000}, "DateRead": {"Timestamp": 1795180000000},
       "Sender": {"GlobalKey": "o-5", "Name": "Jolanta Kowalczyk - O - (ZSE)", "Group": "O"},
       "Receiver": [], "Attachments": []},
      {"Id": "6e1a3c0e-1111-4c4c-9a9a-000000000003", "Subject": "Stara", "Content": "x",
       "DateSent": {"Timestamp": 1700000000000}, "Sender": {"GlobalKey": "t-77", "Name": "Anna Nowak - P - (ZSE)", "Group": "P"}}
    ]
    """#

    static let messagesSent = #"""
    [
      {"Id": "6e1a3c0e-1111-4c4c-9a9a-000000000010", "GlobalKey": "gk-10", "ThreadKey": "tk-10",
       "Subject": "Pytanie", "Content": "Czy jutro jest sprawdzian?",
       "DateSent": {"Timestamp": 1796112000000}, "DateRead": null,
       "Sender": {"GlobalKey": "box-jan", "Name": "Maria Kowalska - R - (Jan Kowalski) - (ZSE)", "Group": "O"},
       "Receiver": [{"GlobalKey": "t-77", "Name": "Anna Nowak - P - (ZSE)", "Group": "P", "HasRead": 1796115600000}]}
    ]
    """#
}
