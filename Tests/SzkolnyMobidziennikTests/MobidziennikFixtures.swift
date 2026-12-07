//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Przykładowe odpowiedzi serwera MobiDziennika (zbudowane na podstawie formatów,
// które parsują moduły aplikacji na Androida — dane fikcyjne).
//

import Foundation
@testable import SzkolnyKit
@testable import SzkolnyMobidziennik

enum Fixtures {
    static let studentId = 100

    /// Profil ucznia i dane logowania gotowe do synchronizacji.
    static func syncData(empty: Bool = false, existing: ProfileData? = nil, arguments: JSON? = nil) -> SyncData {
        var profile = Profile(id: 1, loginStoreId: 1, loginStoreType: .mobidziennik, name: "Jan Kowalski",
                              studentNameLong: "Jan Kowalski", studentNameShort: "Jan K.")
        profile.putStudentData("studentId", studentId)
        profile.empty = empty
        profile.dateSemester1Start = SDate(2024, 9, 2)
        profile.dateSemester2Start = SDate(2025, 1, 20)
        profile.dateYearEnd = SDate(2025, 6, 27)
        let loginStore = LoginStore(id: 1, type: .mobidziennik, mode: .mobidziennikWeb, data: [
            "serverName": "szkola", "username": "jkowalski", "password": "haslo123",
        ])
        return SyncData(profile: profile, loginStore: loginStore, http: HTTPClient(), existing: existing, arguments: arguments)
    }

    /// Dane po sparsowaniu zrzutu bazy (nauczyciele, przedmioty, zespoły…).
    static func syncDataWithDictionaries(empty: Bool = false) throws -> (SyncData, MobidziennikData) {
        let data = syncData(empty: empty)
        let mobi = MobidziennikData(data)
        try mobi.parseApi(apiDump)
        // wyczyść listy — testy endpointów WWW sprawdzają tylko własne wyniki
        data.lessons = []
        data.grades = []
        data.events = []
        data.notices = []
        data.metadata = []
        data.toRemove = []
        return (data, mobi)
    }

    // MARK: - Zrzut bazy (`/api/zrzutbazy`)

    static func dump(_ tables: [Int: [String]]) -> String {
        (0...25).map { (tables[$0] ?? []).joined(separator: "\n") }.joined(separator: "T@B#LA")
    }

    static let apiDump = dump([
        0: [
            "10|*|jkow|x|JAN|kowalski",
            "11|*|anow|x|Anna|Nowak",
            "500|r|mwis|x|Maria|Wiśniewska",
        ],
        3: [
            "1|semestr1_poczatek|x|20240902",
            "2|semestr2_poczatek|x|20250120",
            "3|koniec_roku_szkolnego|x|20250627",
        ],
        4: [
            "1|Matematyka |mat",
            "2|Język polski|pol",
        ],
        7: [
            "50|1|A|1|10",
            "51|1A |gr1|2|11",
            "52|2|B|1|11",
        ],
        8: [
            "100|x|Jan|y|Kowalski|z",
            "100|95.5",
            "101|x|Ola|y|Kowalska|z",
            "101|90",
        ],
        9: [
            "1|100|50|x|7",
            "2|100|51|x|",
            "3|101|52|x|3",
        ],
        14: [
            "300|50|x|3|Sprawdzian|x|ff0000|Funkcje;Równania",
            "301|99|x|1|Inny zespół|x|00ff00|a",
        ],
        17: [
            "400|x|100|1|Pochwała za konkurs|10|1|20241010",
            "401|x|101|0|Inny uczeń|10|1|20241010",
            "402|x|100|0|Brak zadania domowego|11|1|20241011",
        ],
        18: [
            "600|100|10|1|x|1|300|5|0|x|2|5",
            "601|101|10|1|x|1|300|3|0|x|1|3",
            "602|100|10|1|x|1|300|0|0|x|1|0",
            "603|100|10|2|x|1|-1|4|1|x|1|4",
            "604|100|10|2|x|2|-1|5|3|x|1|5",
        ],
        21: [
            "700|10|50|1|20240910|Funkcje liniowe (sprawdzian)|202409100800|20240901120000",
            "701|11|51|2|20240911|Słówka (kartkówka)|202409110855|20240902130000",
            "702|11|99|2|20240912|Inny zespół|202409120000|20240902130000",
            "703|10|50|1|20240913|Wyjście do kina|202409130000|20240902130000",
        ],
        23: [
            "800|Zadania <b>1-5</b><br/>str. 20|20240910|202409100000|x|50|1|10",
            "801|Zadanie innego zespołu|20240910|202409100000|x|99|1|10",
        ],
        24: [
            "1|plan_lekcji|20240904|202409040800|202409040845|Matematyka|Jan|Kowalski|1|A|x|12",
            "2|plan_lekcji|20240904|202409040855|202409040940|Język polski|Anna|Nowak|1|A|x|14",
            "3|lekcja_odwolana|20240905|202409050800|202409050845|Matematyka|Jan|Kowalski|1|A|x|12",
            "4|zastepstwo|20240905|202409050855|202409050940|Język polski|Jan|Kowalski|1|A|x|14",
            "5|plan_lekcji|20240909|202409090800|202409090845|Matematyka|Jan|Kowalski|1|A|x|12",
        ],
    ])

    /// Konto ucznia (bez rodzica) — jedyny użytkownik spoza kadry to sam uczeń.
    static let apiDumpStudentAccount = dump([
        0: ["10|*|jkow|x|Jan|Kowalski", "100|u|jkowalski|x|JAN|KOWALSKI"],
        3: ["1|semestr1_poczatek|x|20240902"],
        8: ["100|x|Jan|y|Kowalski|z", "100|95.5"],
    ])

    // MARK: - Wiadomości

    static let messagesInbox = """
    <html><body><div id="content">
    <table class="spis">
    <tr><th>Temat</th><th></th><th></th><th>Nadawca</th><th>Data</th><th></th></tr>
    <tr class="podswietl" rel="1001"><td>Wycieczka klasowa <a href="#"><img src="spinacz.png"></a></td><td></td><td></td><td>Kowalski Jan</td><td>pt, 4 lut, 09:11</td><td><span class="wiadomosc_nieprzeczytana"></span></td></tr>
    <tr class="podswietl" rel="1000"><td>Zebranie</td><td></td><td></td><td>NOWAK ANNA</td><td>śr, 18 gru, 14:05</td><td><span class="wiadomosc_przeczytana"></span></td></tr>
    </table></div></body></html>
    """

    static let messagesSent = """
    <html><body><div id="content">
    <table class="spis">
    <tr class="podswietl" rel="2001"><td>Pytanie o sprawdzian</td><td><a href="#">zał.</a></td><td><a href="#"><span>Kowalski Jan, Nowak Anna</span></a></td><td>pn, 3 mar, 10:00</td><td>1/2</td></tr>
    <tr class="podswietl" rel="2000"><td>Usprawiedliwienie</td><td></td><td><a href="#"><span>Kowalski Jan</span></a></td><td>wt, 5 lis, 08:00</td><td>1/1</td></tr>
    </table></div></body></html>
    """

    static let messagesAll = """
    <html><body><div id="content">
    <table class="spis">
    <tr class="podswietl" rel="m3001"><td><div>Re: Wycieczka</div></td><td>2025-02-05 10:15</td><td><img src="/img/mail_send.png"></td><td><div>Kowalski Jan, Nowak Anna</div></td></tr>
    <tr class="podswietl" rel="m3000"><td><div>Ogłoszenie</div></td><td>2025-02-01 08:30</td><td><img src="/img/mail_get.png"></td><td><div>Nowak Anna</div></td></tr>
    </table></div></body></html>
    """

    static let messageReceived = """
    <html><body><div id="content">
    <h1>Wycieczka klasowa</h1>
    <div class="wiadomosc_tresc">
    <div class="wiadomosc_naglowek">Nadawca: Kowalski Jan<br/>czas przeczytania: piątek, 7 lutego 2025, godzina 12:34:56</div>
    <p>Treść <b>wiadomości</b></p>
    </div>
    <ul>
    <li><a href="https://szkola.mobidziennik.pl/dziennik/wiadodebrana/?id=1001&amp;zalacznik=555" target="_blank">regulamin.pdf <small style="color:grey">(1.5 MB)</small></a></li>
    <li><a href="https://szkola.mobidziennik.pl/dziennik/wiadodebrana/?id=1001&zalacznik=556" target="_blank">zgoda &amp; podpis.docx</a></li>
    </ul>
    </div></body></html>
    """

    static let messageSent = """
    <html><body><div id="content">
    <div class="wiadomosc_tresc"><p>Dzień dobry</p></div>
    <table class="spis">
    <tr><th>Lp.</th><th>Odbiorca</th><th></th><th></th><th>Przeczytana</th><th>Kiedy</th></tr>
    <tr><td>1</td><td>Kowalski Jan</td><td></td><td></td><td>tak</td><td><small>środa, 5 marca 2025, godzina 12:00:00</small></td></tr>
    <tr><td>2</td><td>Nowak Anna</td><td></td><td></td><td>nie</td><td></td></tr>
    </table>
    </div></body></html>
    """

    static let recipients = """
    <script>
    var config = {
    odbiorcy: [{"typ":"2","nazwa":"Nauczyciele","dane":[{"id":"n10","nazwa":"Kowalski Jan"},{"id":"n12","nazwa":"ZIELIŃSKA EWA"}]},{"typ":"8","nazwa":"Wychowawcy","dane":[{"lista":true,"nazwa":"Wychowawca klasy 1A","dane":[{"id":"n11","nazwa":"Nowak Anna"}]}]},{"typ":"0","nazwa":"Sekretarka","dane":[{"id":"s20","nazwa":"Sekretariat Szkoły"}]}],
    inne: 1
    };
    </script>
    """

    // MARK: - Kalendarz, oceny, frekwencja, plan lekcji

    static let calendar = """
    <script>
    $('#calendar').fullCalendar({
    events: [{"id":"kalendarz;100;900","start":"2024-09-20","color":"#AB0001","title":"Sprawdzian z matematyki","comment":"Rozdział 1"},{"id":"kalendarz;101;901","start":"2024-09-21","color":"#ab0001","title":"Inny uczeń","comment":"x"},{"id":"kalendarz;100;","start":"2024-09-25","color":"#008928","title":"Dzień sportu","comment":"Dzień sportu"},{"id":"wolne;1","start":"2024-09-26","title":"Wolne"}],
    eventClick: function() {}
    });
    </script>
    """

    static let webGrades = """
    <html><body><table class="spis">
    <tr><td><div class="przedmiot">Matematyka</div></td>
    <td>
    <span style="background-color:#2196f3;">&nbsp;Sprawdzian:</span>
    <a rel="600" href="#"><strong>5</strong><sup>3</sup><span>Wartość oceny: <strong>5.00</strong><br>Wpisał(a): <strong>Kowalski Jan</strong><br>Wpisano: <strong>wtorek, 1 października 2024, godzina 12:34:56</strong><br>Liczona do średniej: <strong>tak<br></strong>Średnia ocen: <strong>4.25</strong></span></a>
    <span style="background-color:#4caf50;">&nbsp;Aktywność:</span>
    <a rel="650" href="#"><strong>+</strong><sup>0</sup><small>(Praca na lekcji)</small><span>Wartość oceny: <strong>0.5</strong><br>Wpisał(a): <strong>Kowalski   Jan</strong><br>Wpisano: <strong>środa, 2 października 2024, godzina 08:00:00</strong><br>Liczona do średniej: <strong>nie<br/></strong>Komentarz: <strong>Brawo</strong></span></a>
    </td></tr>
    </table></body></html>
    """

    static let attendance = """
    <html><body>
    <div class="legenda">Legenda: <span style="font-weight: normal;">. obecność,<br/>| nieobecność,<br/>+ nieobecność usprawiedliwiona,<br/>s spóźnienie,<br/>z zwolnienie,<br/>e obecność na e-lekcji,<br/>en nieobecność na e-lekcji</span></div>
    <table class="spis" id="obecnosci_tabela"><tr><th></th><td rel="2024-09-02" colspan="2">Pn</td><td rel="2024-09-03" colspan="1">Wt</td><td rel="2024-09-04" colspan="1">Śr</td></tr><tr><td class="border-right1">Lekcja</td><td class="l"><a href="#"><span>08:00 - 08:45 <strong>Matematyka - Funkcje liniowe</strong> <small>(1A, Kowalski Jan)</small></span></a></td><td class="l"><a href="#"><span>08:55 - 09:40 <strong>Język polski - Lekcja odwołana: wycieczka</strong> <small>(1A, Nowak Anna)</small></span></a></td><td class="l"><a href="#"><span>08:00 - 08:45 <strong>Matematyka - Równania</strong> <small>(1A gr1, Kowalski Jan)</small> / <strong>Język polski - Lektura</strong> <small>(1A gr2, Nowak Anna)</small></span></a></td><td class="wolne" colspan="1">wolne</td></tr><tr><td class="uczen">Jan Kowalski</td><td style="font-size: 9px" class="ob">.</td><td style="font-size: 9px" class="nb">|</td><td style="font-size: 9px" class="e">en</td></tr></table>
    </body></html>
    """

    static let timetable = """
    <html><body>
    <div class="plansc"><div class="plansc_top"><div style="width: 20%;" title="2 września 2024">Pn</div><div style="width: 20%;" title="3 września 2024">Wt</div><div style="width: 20%;" title="4 września 2024">Śr</div><div style="width: 20%;" title="5 września 2024">Cz</div><div style="width: 20%;" title="6 września 2024">Pt</div></div></div>
    <div class="plansc_godz"><div style="top: 0%;">08:00 1</div><div style="top: 7.5%;">08:45</div><div style="top: 10%;">08:55 2</div><div style="top: 17.5%;">09:40</div></div></div>
    <div class="plansc_cnt_w" style="left: 0%; top: 0%;"><div class="plansc_cnt" style="width: 20%; height: 7.5%;" title="Matematyka&lt;br /&gt;1A - Kowalski Jan&lt;br /&gt;08:00 - 08:45 (12)" data-x="1">
        <b>mat</b><br />1A (12)
    </div></div>
    <div class="plansc_cnt_w" style="left: 20%; top: 10%;"><div class="plansc_cnt" style="width: 20%; height: 7.5%;" title="&lt;small&gt;zastępstwo&lt;/small&gt;&lt;br /&gt;Język polski&lt;br /&gt;1A - Nowak Anna&lt;br /&gt;08:55 - 09:40" data-x="1">
        <b>pol</b><br />1A (14)
    </div></div>
    <div class="plansc_cnt_w" style="left: 40%; top: 0%;"><div class="plansc_cnt" style="width: 20%; height: 7.5%;" title="&lt;small&gt;lekcja odwołana&lt;/small&gt;&lt;br /&gt;Matematyka&lt;br /&gt;1A&lt;br /&gt;08:00 - 08:45" data-x="1">
        <b>mat</b><br />1A
    </div></div>
    </body></html>
    """

    // MARK: - Pozostałe

    static let luckyNumberPage = """
    <div id="naglowek"><a href="/dziennik/szczesliwynumerek" class="szczesliwy_numerek" title="Szczęśliwy numerek">07</a></div>
    """

    static let accountProfile = """
    <form><input type="text" name="login" value="jkowalski" /><input type="text" name="email" value="jan.kowalski@example.com" /></form>
    """

    static let homeworkDetails = """
    <table><tr><td>Wpisał(a):</td>
    <th>
    Kowalski Jan, wtorek, 3 września 2024, godzina 12:34:56
    </th></tr></table>
    <p><a href="https://szkola.mobidziennik.pl/dziennik/wyslijzadanie/?id_zadania=800&amp;uczen=100&amp;zalacznik=901" target="_blank">karta_pracy.pdf</a></p>
    <p><a href="https://szkola.mobidziennik.pl/dziennik/wyslijzadanie/?id_zadania=800&amp;uczen=100&amp;zalacznik_rozwiazania=902" target="_blank">rozwiazanie.pdf</a></p>
    """

    static let calendarEventDetails = """
    <h1>Wycieczka do muzeum <small>(wpisał(a) Kowalski Jan w dniu 2024-09-01)</small></h1>
    <p>Szczegóły: <strong>Zbiórka o 8:00<br/>
    Powrót o 15:00</strong><br/></p>
    """
}
