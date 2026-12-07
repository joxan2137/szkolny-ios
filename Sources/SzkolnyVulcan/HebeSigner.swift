//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Generowanie kluczy i podpisywanie zapytań API Hebe (UONET+).
// Odtworzone na podstawie biblioteki `wulkanowy/uonet-request-signer` (hebe-jvm, commit a99ca50a31,
// licencja MIT), używanej przez aplikację na Androida — format nagłówków jest identyczny.
//

import Foundation
import Crypto
import _CryptoExtras

/// Podpisywanie zapytań API Hebe.
public enum HebeSigner {
    /// Para kluczy RSA 2048 w formacie używanym przez Hebe.
    public struct KeyPair: Sendable, Hashable {
        /// Klucz publiczny: Base64 (bez nagłówków i zawijania) z DER `SubjectPublicKeyInfo` (X.509).
        public var publicPem: String
        /// Klucz prywatny: Base64 z DER PKCS#8.
        public var privatePem: String
        /// MD5 (hex) tekstu `publicPem` — identyfikator certyfikatu (`CertificateId`, `keyId`) dla typu `RSA_PEM`.
        public var publicHash: String
    }

    /// Generuje nową parę kluczy RSA 2048 (odpowiednik `generateKeyPair()`).
    public static func generateKeyPair() throws -> KeyPair {
        let key = try _RSA.Signing.PrivateKey(keySize: .bits2048)
        let publicPem = key.publicKey.derRepresentation.base64EncodedString()
        let privatePem = key.pkcs8DERRepresentation.base64EncodedString()
        return KeyPair(publicPem: publicPem, privatePem: privatePem, publicHash: publicHash(publicPem))
    }

    /// MD5 (hex, małe litery) tekstu klucza publicznego.
    public static func publicHash(_ publicPem: String) -> String {
        Insecure.MD5.hash(data: Data(publicPem.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Wczytuje klucz prywatny zapisany jako Base64 (PKCS#8 lub PKCS#1).
    public static func privateKey(_ privatePem: String) throws -> _RSA.Signing.PrivateKey {
        let stripped = privatePem
            .replacingOccurrences(of: "-----BEGIN PRIVATE KEY-----", with: "")
            .replacingOccurrences(of: "-----END PRIVATE KEY-----", with: "")
        guard let der = Data(base64Encoded: stripped, options: .ignoreUnknownCharacters) else {
            throw HebeSignerError.invalidKey
        }
        return try _RSA.Signing.PrivateKey(unsafeDERRepresentation: der)
    }

    /// Nagłówki podpisu zapytania (odpowiednik `getSignatureHeaders`), w kolejności:
    /// `vCanonicalUrl`, `Digest` (tylko z treścią), `vDate`, `Signature`.
    public static func signatureHeaders(keyId: String, privatePem: String, body: String?, requestPath: String,
                                        date: Date) throws -> [(String, String)] {
        try signatureHeaders(keyId: keyId, privateKey: privateKey(privatePem), body: body, requestPath: requestPath, date: date)
    }

    public static func signatureHeaders(keyId: String, privateKey: _RSA.Signing.PrivateKey, body: String?, requestPath: String,
                                        date: Date) throws -> [(String, String)] {
        let canonicalUrl = try self.canonicalUrl(requestPath)
        let digest = body.map { self.digest($0) }
        var headers: [(String, String)] = [("vCanonicalUrl", canonicalUrl)]
        if let digest { headers.append(("Digest", digest)) }
        headers.append(("vDate", rfc1123(date)))

        let headerNames = headers.map(\.0).joined(separator: " ")
        let headerValues = headers.map(\.1).joined()
        let signature = try privateKey.signature(for: SHA256.hash(data: Data(headerValues.utf8)), padding: .insecurePKCS1v1_5)
        let signatureValue = signature.rawRepresentation.base64EncodedString()

        if let digest, let i = headers.firstIndex(where: { $0.0 == "Digest" }) {
            headers[i].1 = "SHA-256=\(digest)"
        }
        // Uwaga: brak cudzysłowu zamykającego po keyId jest zamierzony (zgodny z oryginałem).
        headers.append(("Signature",
                        "keyId=\"\(keyId),headers=\"\(headerNames)\",algorithm=\"sha256\",signature=Base64(sha256withrsa(\(signatureValue)))"))
        return headers
    }

    /// `vCanonicalUrl`: fragment ścieżki od `api/mobile/`, zakodowany jak `URLEncoder.encode` i zapisany małymi literami.
    public static func canonicalUrl(_ path: String) throws -> String {
        guard let match = path.firstMatch("(api/mobile/.+)")?.first else {
            throw HebeSignerError.invalidPath(path)
        }
        return javaURLEncode(match).lowercased()
    }

    /// Base64(SHA-256(treść)).
    public static func digest(_ body: String) -> String {
        Data(SHA256.hash(data: Data(body.utf8))).base64EncodedString()
    }

    /// Data w formacie `DateTimeFormatter.RFC_1123_DATE_TIME` (strefa GMT, dzień miesiąca bez zera wiodącego).
    public static func rfc1123(_ date: Date) -> String {
        let c = gmtCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: date)
        let days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let weekday = days[((c.weekday ?? 1) - 1 + 7) % 7]
        let month = months[max(0, min(11, (c.month ?? 1) - 1))]
        return String(format: "%@, %d %@ %d %02d:%02d:%02d GMT", weekday, c.day ?? 1, month, c.year ?? 1970,
                      c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    /// Kodowanie jak `java.net.URLEncoder.encode(s, "UTF-8")`: litery, cyfry i `.-*_` bez zmian,
    /// spacja → `+`, pozostałe bajty → `%XX` (wielkie litery).
    public static func javaURLEncode(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count)
        for b in s.utf8 {
            switch b {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2E, 0x2D, 0x2A, 0x5F:
                out.unicodeScalars.append(Unicode.Scalar(b))
            case 0x20:
                out.append("+")
            default:
                out += String(format: "%%%02X", b)
            }
        }
        return out
    }

    static let gmtCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "GMT") ?? TimeZone(secondsFromGMT: 0)!
        cal.locale = Locale(identifier: "en_US_POSIX")
        return cal
    }()
}

public enum HebeSignerError: Error, CustomStringConvertible {
    case invalidKey
    case invalidPath(String)

    public var description: String {
        switch self {
        case .invalidKey: return "Nieprawidłowy klucz prywatny"
        case .invalidPath(let p): return "Nieprawidłowy adres zapytania (brak `api/mobile/`): \(p)"
        }
    }
}
