//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Podpisywanie żądań OAuth 1.0a (RFC 5849) metodą HMAC-SHA1 — odpowiednik `buildSignature()`
// z `UsosApi` na Androidzie, zaimplementowany zgodnie ze specyfikacją (kodowanie procentowe wg RFC 3986,
// parametry sortowane po nazwie i wartości, normalizowany adres bazowy).
//

import Foundation
import Crypto

public struct OAuth1Signer: Sendable {
    public var consumerKey: String
    public var consumerSecret: String
    public var token: String?
    public var tokenSecret: String?

    public init(consumerKey: String, consumerSecret: String, token: String? = nil, tokenSecret: String? = nil) {
        self.consumerKey = consumerKey
        self.consumerSecret = consumerSecret
        self.token = token
        self.tokenSecret = tokenSecret
    }

    // MARK: Kodowanie (RFC 5849, 3.6)

    /// Kodowanie procentowe: bez zmian zostają tylko znaki niezarezerwowane `A-Z a-z 0-9 - . _ ~`,
    /// pozostałe bajty UTF-8 jako `%XX` (wielkie litery).
    public static func percentEncode(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count)
        for b in s.utf8 {
            switch b {
            case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
                 UInt8(ascii: "0")...UInt8(ascii: "9"),
                 UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
                out.unicodeScalars.append(Unicode.Scalar(b))
            default:
                out += String(format: "%%%02X", b)
            }
        }
        return out
    }

    /// Dekodowanie `application/x-www-form-urlencoded` (`+` → spacja).
    public static func percentDecode(_ s: String) -> String {
        let plus = s.replacingOccurrences(of: "+", with: " ")
        return plus.removingPercentEncoding ?? plus
    }

    /// Rozbija ciąg `a=1&b=2` na pary (zdekodowane). Puste elementy są pomijane.
    public static func parseQuery(_ query: String) -> [(String, String)] {
        query.split(separator: "&").map { part in
            let kv = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let name = percentDecode(String(kv[0]))
            let value = kv.count > 1 ? percentDecode(String(kv[1])) : ""
            return (name, value)
        }
    }

    /// Ciało `application/x-www-form-urlencoded` (kodowanie jak w podpisie).
    public static func formEncode(_ params: [(String, String)]) -> String {
        params.map { "\(percentEncode($0.0))=\(percentEncode($0.1))" }.joined(separator: "&")
    }

    // MARK: Ciąg bazowy podpisu (RFC 5849, 3.4.1)

    /// Znormalizowane parametry: zakodowane, posortowane po nazwie, a potem po wartości (porządek bajtowy).
    public static func normalizedParameters(_ params: [(String, String)]) -> String {
        params.map { (percentEncode($0.0), percentEncode($0.1)) }
            .sorted { a, b in
                if a.0 != b.0 { return a.0.utf8.lexicographicallyPrecedes(b.0.utf8) }
                return a.1.utf8.lexicographicallyPrecedes(b.1.utf8)
            }
            .map { "\($0.0)=\($0.1)" }
            .joined(separator: "&")
    }

    /// Adres bazowy: schemat i host małymi literami, port tylko niestandardowy, bez zapytania i fragmentu.
    public static func baseStringURI(_ url: URL) -> String {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url.absoluteString }
        let scheme = (comps.scheme ?? "http").lowercased()
        let host = (comps.host ?? "").lowercased()
        var result = "\(scheme)://\(host)"
        if let port = comps.port, !((scheme == "http" && port == 80) || (scheme == "https" && port == 443)) {
            result += ":\(port)"
        }
        let path = comps.percentEncodedPath
        result += path.isEmpty ? "/" : path
        return result
    }

    /// `METODA&adres&parametry` — `parameters` to parametry ciała i protokołu (bez `oauth_signature` i `realm`);
    /// parametry zapytania z `url` są dodawane automatycznie.
    public static func signatureBaseString(method: String, url: URL, parameters: [(String, String)]) -> String {
        var all = parameters
        if let query = URLComponents(url: url, resolvingAgainstBaseURL: true)?.percentEncodedQuery {
            all += parseQuery(query)
        }
        return [
            method.uppercased(),
            percentEncode(baseStringURI(url)),
            percentEncode(normalizedParameters(all)),
        ].joined(separator: "&")
    }

    // MARK: Podpis (RFC 5849, 3.4.2)

    /// HMAC-SHA1 zakodowany w Base64.
    public static func hmacSHA1(_ text: String, key: String) -> String {
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: Data(text.utf8), using: SymmetricKey(data: Data(key.utf8)))
        return Data(mac).base64EncodedString()
    }

    public static func signature(baseString: String, consumerSecret: String, tokenSecret: String?) -> String {
        let key = "\(percentEncode(consumerSecret))&\(percentEncode(tokenSecret ?? ""))"
        return hmacSHA1(baseString, key: key)
    }

    // MARK: Parametry protokołu i nagłówek

    /// Parametry `oauth_*` (bez podpisu). `oauth_token` jest pomijany, gdy brak tokenu.
    public func oauthParameters(nonce: String, timestamp: String) -> [(String, String)] {
        var params: [(String, String)] = [
            ("oauth_consumer_key", consumerKey),
            ("oauth_nonce", nonce),
            ("oauth_signature_method", "HMAC-SHA1"),
            ("oauth_timestamp", timestamp),
        ]
        if let token, !token.isEmpty {
            params.append(("oauth_token", token))
        }
        params.append(("oauth_version", "1.0"))
        return params
    }

    /// Zwraca parametry protokołu razem z `oauth_signature`.
    public func sign(method: String, url: URL, parameters: [(String, String)],
                     nonce: String = UUID().uuidString,
                     timestamp: String = String(Int64(Foundation.Date().timeIntervalSince1970)),
                     extraOAuthParameters: [(String, String)] = []) -> [(String, String)] {
        var oauth = oauthParameters(nonce: nonce, timestamp: timestamp) + extraOAuthParameters
        let base = OAuth1Signer.signatureBaseString(method: method, url: url, parameters: parameters + oauth)
        oauth.append(("oauth_signature", OAuth1Signer.signature(baseString: base, consumerSecret: consumerSecret,
                                                                tokenSecret: tokenSecret)))
        return oauth
    }

    /// Wartość nagłówka `Authorization: OAuth …` (RFC 5849, 3.5.1).
    public func authorizationHeader(method: String, url: URL, parameters: [(String, String)],
                                    nonce: String = UUID().uuidString,
                                    timestamp: String = String(Int64(Foundation.Date().timeIntervalSince1970)),
                                    extraOAuthParameters: [(String, String)] = [],
                                    realm: String? = nil) -> String {
        let oauth = sign(method: method, url: url, parameters: parameters, nonce: nonce, timestamp: timestamp,
                         extraOAuthParameters: extraOAuthParameters)
        var parts: [String] = []
        if let realm {
            let quoted = realm.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            parts.append("realm=\"\(quoted)\"")
        }
        parts += oauth.map { "\(OAuth1Signer.percentEncode($0.0))=\"\(OAuth1Signer.percentEncode($0.1))\"" }
        return "OAuth " + parts.joined(separator: ", ")
    }
}
