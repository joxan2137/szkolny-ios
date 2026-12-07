// swift-tools-version:5.9
//
// Szkolny iOS — nieoficjalny port aplikacji Szkolny.eu (https://github.com/szkolny-eu/szkolny-android)
// Licencja: GNU GPLv3 (patrz LICENSE)
//
import PackageDescription

let package = Package(
    name: "SzkolnyKit",
    defaultLocalization: "pl",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "SzkolnyKit", targets: ["SzkolnyKit"]),
        .library(name: "SzkolnyEdziennik", targets: ["SzkolnyEdziennik"]),
    ],
    // Brak zależności zewnętrznych: tylko Swift i frameworki systemowe
    // (Foundation, CryptoKit, Security, CommonCrypto). Parser HTML jest częścią SzkolnyKit.
    dependencies: [],
    targets: [
        // Rdzeń: modele, magazyn danych, synchronizacja, narzędzia (bez zależności od UI).
        .target(name: "SzkolnyKit"),
        // Implementacje e-dzienników — każdy w osobnym module.
        .target(name: "SzkolnyLibrus", dependencies: ["SzkolnyKit"]),
        .target(name: "SzkolnyVulcan", dependencies: ["SzkolnyKit"]),
        .target(name: "SzkolnyMobidziennik", dependencies: ["SzkolnyKit"]),
        .target(name: "SzkolnyPodlasie", dependencies: ["SzkolnyKit"]),
        .target(name: "SzkolnyUsos", dependencies: ["SzkolnyKit"]),
        // Rejestr wszystkich e-dzienników (używany przez aplikację).
        .target(
            name: "SzkolnyEdziennik",
            dependencies: [
                "SzkolnyKit",
                "SzkolnyLibrus",
                "SzkolnyVulcan",
                "SzkolnyMobidziennik",
                "SzkolnyPodlasie",
                "SzkolnyUsos",
            ]
        ),
        .testTarget(name: "SzkolnyKitTests", dependencies: ["SzkolnyKit"]),
        .testTarget(name: "SzkolnyLibrusTests", dependencies: ["SzkolnyLibrus"]),
        .testTarget(name: "SzkolnyVulcanTests", dependencies: ["SzkolnyVulcan"]),
        .testTarget(name: "SzkolnyMobidziennikTests", dependencies: ["SzkolnyMobidziennik"]),
        .testTarget(name: "SzkolnyPodlasieTests", dependencies: ["SzkolnyPodlasie"]),
        .testTarget(name: "SzkolnyUsosTests", dependencies: ["SzkolnyUsos"]),
    ]
)
