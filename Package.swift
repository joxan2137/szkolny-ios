// swift-tools-version:5.9
//
// Szkolny iOS — nieoficjalny port aplikacji Szkolny.eu (https://github.com/szkolny-eu/szkolny-android)
// Licencja: GNU GPLv3 (patrz LICENSE)
//
import PackageDescription

let package = Package(
    name: "SzkolnyKit",
    defaultLocalization: "pl",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "SzkolnyKit", targets: ["SzkolnyKit"]),
        .library(name: "SzkolnyEdziennik", targets: ["SzkolnyEdziennik"]),
    ],
    dependencies: [
        .package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.7.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"4.0.0"),
        .package(url: "https://github.com/apple/swift-certificates.git", from: "1.0.0"),
    ],
    targets: [
        // Rdzeń: modele, magazyn danych, synchronizacja, narzędzia (bez zależności od UI).
        .target(
            name: "SzkolnyKit",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
        // Implementacje e-dzienników — każdy w osobnym module.
        .target(name: "SzkolnyLibrus", dependencies: ["SzkolnyKit", "SwiftSoup"]),
        .target(
            name: "SzkolnyVulcan",
            dependencies: [
                "SzkolnyKit",
                "SwiftSoup",
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "_CryptoExtras", package: "swift-crypto"),
                .product(name: "X509", package: "swift-certificates"),
            ]
        ),
        .target(name: "SzkolnyMobidziennik", dependencies: ["SzkolnyKit", "SwiftSoup"]),
        .target(name: "SzkolnyPodlasie", dependencies: ["SzkolnyKit"]),
        .target(
            name: "SzkolnyUsos",
            dependencies: [
                "SzkolnyKit",
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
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
