# Przewodnik: port modułu e-dziennika na iOS

Ten dokument opisuje, jak moduły e-dzienników z aplikacji [szkolny-android](https://github.com/szkolny-eu/szkolny-android)
(`app/src/main/java/pl/szczodrzynski/edziennik/data/api/edziennik/<nazwa>/`) są przenoszone do Swifta.

## Struktura pakietu

| Moduł SwiftPM            | Zawartość                                                    |
|--------------------------|--------------------------------------------------------------|
| `SzkolnyKit`             | modele, `SyncData`, `SyncManager`, `DataStore`, narzędzia    |
| `SzkolnyLibrus`          | Librus Synergia (API + Synergia + Wiadomości)                |
| `SzkolnyVulcan`          | Vulcan UONET+ (API Hebe)                                      |
| `SzkolnyMobidziennik`    | Mobidziennik (strona WWW + API2)                             |
| `SzkolnyPodlasie`        | Platforma Edukacyjna Podlasie                                |
| `SzkolnyUsos`            | USOS (OAuth 1.0a)                                            |
| `SzkolnyEdziennik`       | rejestr wszystkich modułów (`SzkolnyEdziennik.registerAll()`)|

Moduł e-dziennika zależy tylko od `SzkolnyKit` — projekt nie ma żadnych zależności zewnętrznych
(kryptografia: CryptoKit/Security/CommonCrypto przez `Hashing` i `HebeRSA`; HTML: własny parser `HTMLDocument`).

## Odpowiedniki klas z Androida

| Android (Kotlin)                          | iOS (Swift)                                               |
|-------------------------------------------|-----------------------------------------------------------|
| `EdziennikInterface` + klasa `Librus` itd.| protokół `Edziennik` (`Sources/SzkolnyKit/Sync/Edziennik.swift`) |
| `Data` / `DataLibrus`                     | `SyncData` (wspólny) + własne rozszerzenia/akcesory modułu |
| `data.gradeList.add(...)`                 | `data.grades.append(...)`                                 |
| `data.lessonList`, `eventList`, …         | `data.lessons`, `data.events`, …                          |
| `data.teacherList[id]` (LongSparseArray)  | `data.teachers[id]` (`[Int64: Teacher]`)                  |
| `data.gradeCategories`                    | `data.gradeCategories` (klucz `"typ:id"`), `data.gradeCategory(id, type:)`, `data.addGradeCategory(_:)` |
| `data.metadataList.add(Metadata(...))`    | `data.addMetadata(.grade, id)` (seen/notified domyślnie = `profile.empty`) |
| `data.toRemove.add(DataRemoveModel...)`   | `data.toRemove.append(.timetableBetween(a, b))` itd. (`RemoveModel`) |
| `data.setSyncNext(ENDPOINT, SYNC_ALWAYS)` | `data.setSyncNext(ENDPOINT, syncIn: SYNC_ALWAYS)`         |
| `lastSync` w endpointach                  | `data.lastSync(ENDPOINT)` / `data.shouldSync(ENDPOINT)`   |
| `loginStore.getLoginData("x", null)`      | `data.loginStore.getLoginData("x")`                      |
| `loginStore.putLoginData("x", v)`         | `data.loginStore.putLoginData("x", v)`                   |
| `profile.getStudentData("x", null)`       | `data.profile?.getStudentData("x")`                       |
| `profile.putStudentData("x", v)`          | `data.profile?.putStudentData("x", v)`                    |
| `Date` / `Time` (pl.szczodrzynski…utils)  | `SDate` / `STime` (`Sources/SzkolnyKit/Util`)             |
| `Date.fromY_m_d(s)`                       | `SDate.fromYmd(s)`                                        |
| `Date.fromIso(s)` (ms)                    | `SDate.isoToMillis(s)`                                    |
| `Time.fromH_m(s)`                         | `STime.fromHm(s)`                                         |
| `date.combineWith(time)`                  | `date.combine(with: time)`                                |
| `JsonObject.getString("K")` itd.          | `JSON.getString("K")`, `getInt`, `getLong`, `getFloat`, `getBoolean`, `getJsonObject`, `getJsonArray` |
| `String.crc32()`                          | `"…".crc32`                                               |
| `colorFromName(name)`                     | `Colors.fromName(name)`                                   |
| `Utils.getGradeValue(name)`               | `GradesManager.value(of: name)`                          |
| `data.getTeacher(...)`, `getSubject`, `getTeam`, `getTeacherByLastFirst`… | te same metody na `SyncData` |
| OkHttp / Volley / Retrofit                | `data.http` (`HTTPClient`): `get`, `postForm`, `postJSON`, `send(HTTPRequest)` |
| Jsoup / jspoon                            | `HTMLDocument.parse(html)` / `parseXML(xml)` (`Sources/SzkolnyKit/Util/HTML*.swift`): `select`, `selectFirst`, `text`, `ownText`, `attr`, `html`, `outerHtml`; `[HTMLElement]` ma pomocnicze `text`, `eachText`, `attr` jak `Elements` |
| Wyrażenia regularne Kotlina               | `String.firstMatch(_:)`, `allMatches(_:)`, `replacingRegex(_:with:)` |
| `data.error(...)` (błąd krytyczny)        | `throw ApiError(.kod, message:, response:, tag:)`        |
| błąd pojedynczego endpointu               | `data.warn(error, tag:)` i kontynuacja                    |
| `EventBus.post(FirstLoginFinishedEvent)`  | `data.firstLoginProfiles = [...]`                         |

## Zasady

* Wszystkie operacje są `async throws`. Endpointy wykonuje się sekwencyjnie (jak na Androidzie), sprawdzając
  `try data.checkCancelled()` między nimi i raportując postęp przez `data.progress(ułamek, "Opis")`.
* Błąd pojedynczego endpointu (np. brak uprawnień do ogłoszeń) nie powinien przerywać całej synchronizacji —
  użyj `data.warn(error, tag:)`. Błędy logowania są krytyczne (`throw`).
* Tokeny i inne dane logowania zapisuj w `data.loginStore` (trafia do pęku kluczy), a dane ucznia w
  `data.profile.studentData`. `SyncManager` zapisuje oba po każdej operacji — także po błędzie.
* Ciasteczka sesji są automatycznie zapamiętywane w `data.http.cookies` i przywracane przy kolejnej operacji.
* Identyfikatory muszą być deterministyczne między synchronizacjami (nie używaj `hashValue` — jest losowany;
  użyj `crc32` albo `FNV1a`).
* `features` pusty = pełna synchronizacja (wszystkie funkcje obsługiwane przez dziennik).
  Zbiór `FeatureType.necessary` (dane ucznia, nauczyciele, przedmioty…) jest pobierany zawsze, gdy jest potrzebny.
* Plan lekcji: argument `data.arguments?.getString("weekStart")` (`yyyy-MM-dd`) wskazuje tydzień do pobrania.
* Logowanie przez przeglądarkę (OAuth, CAPTCHA): rzuć
  `ApiError(.loginUserActionRequired, userAction: .oauth(url:callbackScheme:loginData:))`; aplikacja otworzy stronę,
  a następnie ponownie wywoła `firstLogin` z `loginData` + `oauthCallbackUrl`. Podczas zwykłej synchronizacji
  aplikacja ponawia `sync` z argumentem `oauthCallbackUrl`, który `SyncManager` wpisuje do `data.loginStore.data`.
  `callbackScheme` to schemat (np. `app`) albo prefiks adresu z własnym schematem (np. `szkolny://usos-oauth`);
  strona jest otwierana w systemowym `ASWebAuthenticationSession` (sesja efemeryczna), który przechwytuje
  przekierowanie na ten schemat — adres zwrotny musi więc używać własnego schematu, nie `http(s)`.
* `data.setSeenMetadata` działa jak `setSeenMetadataList` z Androida: istniejące metadane dostają nową wartość `seen`,
  nowe są dodawane z podanymi flagami `seen`/`notified`.
* Formularz logowania w aplikacji jest generowany z `static var loginModes: [LoginModeInfo]` — klucze pól
  (`LoginField.key`) trafiają do `data.loginStore.data`.

## Budowanie i testy (Linux, Docker)

```sh
# kompilacja jednego modułu
swift build --target SzkolnyLibrus
# testy jednego modułu
swift test --filter SzkolnyLibrusTests
```

Testy modułów e-dzienników opierają się na zapisanych odpowiedziach serwera (fixtures) — nie wymagają konta.

## Stan modułów

| Moduł | Zakres | Pominięte |
|---|---|---|
| Librus | logowanie e-mail (Portal, OAuth + CAPTCHA w przeglądarce), Synergia, JST; całe API; strony Synergii; moduł wiadomości | konfiguracja push (FCM), CAPTCHA modułu wiadomości (zastąpione Synergią) |
| Vulcan | Hebe: rejestracja urządzenia (RSA), podpisywanie żądań, wszystkie endpointy `data/hebe/*`, wiadomości, dekoder QR | logowanie WWW (CUFS/ADFS) |
| Mobidziennik | logowanie WWW, zrzut bazy, strony WWW (wiadomości, kalendarz, frekwencja, plan), API2 | push |
| Podlasie | token, wszystkie endpointy | (brak wiadomości również na Androidzie) |
| USOS | OAuth 1.0a (własny klucz uczelni), plan, oceny, semestry | lista uczelni z serwera Szkolny.eu |

Żaden moduł nie był testowany na prawdziwym koncie — testy korzystają z odpowiedzi odtworzonych na podstawie kodu
aplikacji na Androida.
