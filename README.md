# Szkolny — port aplikacji [Szkolny.eu](https://szkolny.eu/) na iOS

Nieoficjalny port aplikacji [Szkolny.eu](https://github.com/szkolny-eu/szkolny-android) (Android) na iOS / iPadOS,
napisany w Swift i SwiftUI. Aplikacja pozwala przeglądać dane z kilku polskich e-dzienników w jednym miejscu:
plan lekcji, oceny, terminarz, zadania domowe, frekwencję, uwagi, wiadomości, ogłoszenia i szczęśliwy numerek.

> **To nie jest oficjalna aplikacja Szkolny.eu.** Projekt nie jest powiązany z autorami Szkolny.eu ani
> z producentami e-dzienników. Kod modułów e-dzienników został przeniesiony z oryginalnej aplikacji
> (Kotlin → Swift) zgodnie z licencją GNU GPLv3.

## Obsługiwane e-dzienniki

| E-dziennik | Sposób logowania | Uwagi |
|---|---|---|
| Librus Synergia | konto Librus Rodzina (e-mail), login Synergia, JST | |
| Vulcan UONET+ | aplikacja mobilna (Hebe): token, symbol, PIN | |
| Mobidziennik | serwer, login, hasło (strona WWW) | |
| Platforma Edukacyjna Podlasie | token | |
| USOS | OAuth 1.0a w przeglądarce | wymaga własnego klucza API uczelni (consumer key/secret) |
| Wersja demonstracyjna | — | przykładowe dane, bez połączenia z internetem |

Moduły zostały przetestowane na danych przykładowych (testy jednostkowe na zapisanych odpowiedziach serwerów).
Ponieważ e-dzienniki często zmieniają swoje API, niektóre funkcje mogą wymagać poprawek po testach na prawdziwych kontach —
zgłoszenia i poprawki są mile widziane.

### Czego brakuje względem wersji na Androida

- **Funkcje serwera Szkolny.eu** (udostępnianie wydarzeń klasie, powiadomienia push z serwera, synchronizacja między
  urządzeniami, zgłaszanie błędów). Wymagają one podpisywania żądań natywną biblioteką oryginalnej aplikacji
  i klucza API, które nie są publiczne. Dane są pobierane bezpośrednio z e-dzienników na urządzeniu.
- **Powiadomienia w czasie rzeczywistym** — iOS nie pozwala na stałą pracę w tle. Synchronizacja w tle
  (`BGAppRefreshTask`) jest uruchamiana przez system w nieregularnych odstępach; powiadomienia o nowych ocenach itp.
  są lokalne.
- Widżety (planowane), motywy kolorystyczne, „Zarządzanie ocenami” w pełnym zakresie, kalkulator średniej.

## Struktura projektu

```
Package.swift                 pakiet SwiftPM (logika, bez UI — kompiluje się także na Linuksie)
Sources/SzkolnyKit            rdzeń: modele danych, synchronizacja, HTTP/ciasteczka, magazyn danych, średnie, powiadomienia
Sources/SzkolnyLibrus         moduł Librus
Sources/SzkolnyVulcan         moduł Vulcan (Hebe)
Sources/SzkolnyMobidziennik   moduł Mobidziennik
Sources/SzkolnyPodlasie       moduł Platforma Edukacyjna Podlasie
Sources/SzkolnyUsos           moduł USOS
Sources/SzkolnyEdziennik      rejestracja wszystkich modułów (produkt używany przez aplikację)
Tests/                        testy jednostkowe (dane przykładowe zamiast prawdziwych serwerów)
App/                          aplikacja SwiftUI (projekt XcodeGen)
docs/PORTING.md               mapowanie klas Android → iOS, decyzje projektowe
```

## Budowanie

Wymagania: macOS z Xcode 15 lub nowszym, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
git clone https://github.com/joxan2137/szkolny-ios.git
cd szkolny-ios/App
xcodegen generate
open Szkolny.xcodeproj
```

W Xcode wybierz swój zespół (Signing & Capabilities) i uruchom aplikację na symulatorze lub urządzeniu.
Minimalna wersja systemu: iOS 16.

Testy logiki (działają na macOS i Linuksie):

```bash
swift test
```

Workflow GitHub Actions (`.github/workflows/ios.yml`) uruchamia testy, buduje aplikację na symulator
oraz tworzy niepodpisany plik IPA (do samodzielnego podpisania, np. przez AltStore/Sideloadly).

## Licencja i wymagania dotyczące kompilacji

Projekt jest objęty licencją **GNU General Public License v3.0** — tak jak oryginalna aplikacja Szkolny.eu.
Pełny tekst licencji znajduje się w pliku [LICENSE](LICENSE).

Zgodnie z zasadami oryginalnego projektu:

- jeśli rozpowszechniasz zmodyfikowaną wersję aplikacji, **musisz opublikować jej kod źródłowy** w publicznym
  repozytorium (fork), razem ze wszystkimi zmianami;
- nie wolno usuwać mechanizmu weryfikacji kompilacji. Skrypt `App/Scripts/embed-git-info.sh` zapisuje w aplikacji
  rewizję git i adres repozytorium, a `BuildInfo.validate()` przy starcie sprawdza, czy wersja „release” została
  zbudowana z czystej, opublikowanej rewizji publicznego repozytorium na GitHubie. Kompilacje „debug” wyświetlają
  jedynie jednorazową informację.

Wykorzystane biblioteki: [SwiftSoup](https://github.com/scinfu/SwiftSoup) (MIT),
[swift-crypto](https://github.com/apple/swift-crypto) i [swift-certificates](https://github.com/apple/swift-certificates)
(Apache 2.0). Ikona aplikacji pochodzi z oryginalnego projektu Szkolny.eu (GPLv3).

## Bezpieczeństwo i prywatność

Dane logowania (hasła, tokeny, klucze) są przechowywane wyłącznie na urządzeniu, w pęku kluczy iOS
(`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`). Pobrane dane z e-dziennika są zapisywane lokalnie
w katalogu aplikacji. Aplikacja nie wysyła danych na żadne inne serwery poza serwerami e-dzienników oraz
jednym zapytaniem do API GitHuba (weryfikacja kompilacji „release”).
