//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Testy podpisywania zapytań Hebe — wektory testowe z biblioteki `wulkanowy/uonet-request-signer`
// (hebe-jvm, `SignerTest.kt`, licencja MIT).
//

import XCTest
import SzkolnyKit
@testable import SzkolnyVulcan

final class HebeSignerTests: XCTestCase {
    static let fullUrl = "/powiatwulkanowy/123456/api/mobile/register/hebe?lastSyncDate=null"
    static let keyId = "7eba57e1ddba1c249d097a9ff1c9ccdd45351a6a"
    static let privatePem = "MIIEvgIBADANBgkqhkiG9w0BAQEFAASCBKgwggSkAgEAAoIBAQDCbF5Tt176EpB4cX5U+PZE0XytjJ9ABDZFaBFDkaexbkuNeuLOaARjQEOlUoBmpZQXxAF8HlYqeTvPiTcnSfQIS6EdqpICuQNdwvy6CHFAe2imkbbB0aHPsGep6zH8ZxHbssazkTCnGy0j2ZtGT2/iy1GEvc/p2bOkCVcR1H1GqFp+/XpfaMwi2SRCwc67K8Fu8TjSDKNvcRT9nuenGoPA1CWoOiOCxhQA6gnB8LULPel6TVDxeBVdYor/z2GxFe/m0pa7XAKzveuUDhH8k8NlNG65MjvZhgy9iFs+eBUq7lCZ0nuIsDzjnUrLSl4ciYKj9d94qrUyF8L8D9Rl+0WlAgMBAAECggEAQ6jg3rNmyxIg0rl0ZG/LjEF26RKR7P5KQLcpouESga3HfzHvsjMCq+OWZvciFhazRd4BQkdwZxGPnfa7ieGzmhtvs1pDu8zU/hE4UClV+EG6NpVpC2Q/sn5KZRijaZoY3eMGQUFatBzCBcLZxYspfbyR3ucLbu9DE+foNB1Fh4u9RCDj3bClTsqPcNBIaLMpYr3f/bM1fFbS9LrJ7AXZQtGg/2MH58WsvV67SiYAQqGCzld/Jp74gmod4Ii0w2XWZ7OeixdF2xr1j7TK0dUUlrrOrb1cgOWSOEXyy3RX/iF7R8uuLXiRfo1URh6VNPoOtrC6fHCrCp1iRBo08qOk4QKBgQDxqLrWA7gKcTr2yQeGfETXOAYi0xqbNj5A9eVC0XngxnFuwWc5zyg3Ps3c0UK2qTSSFv4SoeEHQM+U0+9LjYzIRSUH7zy4zBrBlLtTQCysSuuZ9QfgO55b3/QEYkyx6Hz/z/gg53jKHjsUKIftGMwJ6C1M2svbBNYCsWrUuYcsbQKBgQDN9gkVDABIeWUtKDHyB5HGcVbsg7Ji7GhMjdFA0GB+9kR0doKNctrzxKn65BI2uTWg+mxaw5V+UeJOIaeFsv2uClYJYn1F55VT7NIx3CLFv6zFRSiMSKz2W+NkwGjQqR7D3DeEyalpjeQeMdpHZg27LMbdVkzy/cK8EM9ZQlRLGQKBgQCpB2wn5dIE+85Sb6pj1ugP4Y/pK9+gUQCaT2RcqEingCY3Ye/h75QhkDxOB9CyEwhCZvKv9aqAeES5xMPMBOZD7plIQ34lhB3y6SVdxbV5ja3dshYgMZNCkBMOPfOHPSaxh7X2zfEe7qZEI1Vv8bhF9bA54ZBVUbyfhZlD0cFKwQKBgQC9BnXHb0BDQ8br7twH+ZJ8wkC4yRXLXJVMzUujZJtrarHhAXNIRoVU/MXUkcV1m/3wRGV119M4IAbHFnQdbO0N8kaMTmwS4DxYzh0LzbHMM+JpGtPgDENRx3unWD/aYZzuvQnnQP3O9n7Kh46BwNQRWUMamL3+tY8n83WZwhqC4QKBgBTUzHy0sEEZ3hYgwU2ygbzC0vPladw2KqtKy+0LdHtx5pqE4/pvhVMpRRTNBDiAvb5lZmMB/B3CzoiMQOwczuus8Xsx7bEci28DzQ+g2zt0/bC2Xl+992Ass5PP5NtOrP/9QiTNgoFSCrVnZnNzQqpjCrFsjfOD2fiuFLCD6zi6"
    /// 2021-02-18T16:36:53Z
    static let date = Date(timeIntervalSince1970: 1613666213)

    private func dict(_ headers: [(String, String)]) -> [String: String] {
        Dictionary(headers, uniquingKeysWith: { a, _ in a })
    }

    func testSignatureWithBody() throws {
        try XCTSkipUnless(HebePrivateKey.isSupported, "RSA wymaga frameworka Security (platformy Apple)")
        let headers = try HebeSigner.signatureHeaders(keyId: Self.keyId, privatePem: Self.privatePem, body: "{}",
                                                      requestPath: Self.fullUrl, date: Self.date)
        let h = dict(headers)
        XCTAssertEqual(headers.map(\.0), ["vCanonicalUrl", "Digest", "vDate", "Signature"])
        XCTAssertEqual(h["Digest"], "SHA-256=RBNvo1WzZ4oRRq0W9+hknpT7T8If536DEMBg9hyq/4o=")
        XCTAssertEqual(h["vCanonicalUrl"], "api%2fmobile%2fregister%2fhebe%3flastsyncdate%3dnull")
        XCTAssertEqual(h["vDate"], "Thu, 18 Feb 2021 16:36:53 GMT")
        XCTAssertEqual(h["Signature"], "keyId=\"7eba57e1ddba1c249d097a9ff1c9ccdd45351a6a,"
            + "headers=\"vCanonicalUrl Digest vDate\","
            + "algorithm=\"sha256\","
            + "signature=Base64(sha256withrsa(JLdhYWv05+f7KTstWsCgt0rU2QQpA+jZM6VaVKFYe0Q4hrKKVq5/ZPB3ttBJ0RwD+MGX2mePkYm3BiLdCOqoZfAyylpHCnnQ4lbFOX45sMogQQoFbhmIQF1ZwVxRKrn/lbrd+VsLsInXWn74CMNIOz55p/WrwV3J+w5g1FpYSRM/LVzQMXvcRRXx6WSmfo/qd1H6TH33EVU+fPTw3lhGpAPDl+clZyUDyfWrmxaRvJ/ag2LNdtGVNXDQfyMO7diOJQtqUnWsJoMh5iNFApd9nHgB1Fkmb62aDwGDGtDz65IA7ArdjNW56IXeogQyp+Vv/icap3/ujdQl5zjXssL4Sg==))")
    }

    func testSignatureWithoutBody() throws {
        try XCTSkipUnless(HebePrivateKey.isSupported, "RSA wymaga frameworka Security (platformy Apple)")
        let headers = try HebeSigner.signatureHeaders(keyId: Self.keyId, privatePem: Self.privatePem, body: nil,
                                                      requestPath: Self.fullUrl, date: Self.date)
        let h = dict(headers)
        XCTAssertEqual(headers.map(\.0), ["vCanonicalUrl", "vDate", "Signature"])
        XCTAssertNil(h["Digest"])
        XCTAssertEqual(h["vCanonicalUrl"], "api%2fmobile%2fregister%2fhebe%3flastsyncdate%3dnull")
        XCTAssertEqual(h["vDate"], "Thu, 18 Feb 2021 16:36:53 GMT")
        XCTAssertEqual(h["Signature"], "keyId=\"7eba57e1ddba1c249d097a9ff1c9ccdd45351a6a,"
            + "headers=\"vCanonicalUrl vDate\","
            + "algorithm=\"sha256\","
            + "signature=Base64(sha256withrsa(HF8AbXOjH8CBu+xfviwSXz46GwuRDQL47Bb6rIumdEZ0l6sUF7oMakhFVPBc3G43sNSSIZsxTgdBu0GB+66OHj1ce6/E5WTUi01/chs22mqTFfGbkqQ2eebmmSciW1qGiYy/0IfwidTVJXJa4EYWjsM3538WMvaeoOuqAKOwrOGgQG0qmuR8ZUKIit3R0BbQTTBlV5jX2MVTmTTo2Knx5q9Hz5PTPdyzuKYGD5mXRhx42WK6EzSzxzbdY8+s3esCCEEAeXQS+Bps0nF+h8xFXwc+QHgPjlGVX2HE/EEw+Kp6AW3ub8QjvbvO+mkNU/JaFQBOvRvCy0heMjOTt66QxA==))")
    }

    func testPrivateKeyWithPemHeaders() throws {
        try XCTSkipUnless(HebePrivateKey.isSupported, "RSA wymaga frameworka Security (platformy Apple)")
        let wrapped = "-----BEGIN PRIVATE KEY-----\n" + Self.privatePem + "\n-----END PRIVATE KEY-----"
        let a = try HebeSigner.privateKey(wrapped)
        let b = try HebeSigner.privateKey(Self.privatePem)
        XCTAssertEqual(try a.publicKey().spkiDER(), try b.publicKey().spkiDER())
        // klucz publiczny wyliczony z DER klucza prywatnego = klucz z Security
        let privateDer = [UInt8](Data(base64Encoded: Self.privatePem)!)
        XCTAssertEqual(DER.spki(fromPrivate: privateDer).map { Data($0) }, try b.publicKey().spkiDER())
        XCTAssertThrowsError(try HebeSigner.privateKey("not a key"))
    }

    func testGeneratedKeyPair() throws {
        try XCTSkipUnless(HebePrivateKey.isSupported, "RSA wymaga frameworka Security (platformy Apple)")
        let pair = try HebeSigner.generateKeyPair()
        // MD5 tekstu klucza publicznego (hex)
        XCTAssertEqual(pair.publicHash, HebeSigner.publicHash(pair.publicPem))
        XCTAssertEqual(pair.publicHash.count, 32)
        XCTAssertNil(pair.publicHash.first { !"0123456789abcdef".contains($0) })
        // klucz publiczny: X.509 SubjectPublicKeyInfo, RSA 2048
        let publicDer = try XCTUnwrap(Data(base64Encoded: pair.publicPem))
        let publicKey = try HebePublicKey(der: publicDer)
        XCTAssertEqual(publicKey.keySizeInBits, 2048)
        XCTAssertTrue(publicDer.starts(with: [0x30, 0x82]))
        // klucz prywatny: PKCS#8 (nagłówek z identyfikatorem rsaEncryption)
        let privateDer = try XCTUnwrap(Data(base64Encoded: pair.privatePem))
        XCTAssertNotNil(privateDer.range(of: Data([0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01])))
        // podpis weryfikowalny kluczem publicznym
        let headers = try HebeSigner.signatureHeaders(keyId: pair.publicHash, privatePem: pair.privatePem, body: "{\"a\":1}",
                                                      requestPath: "https://x/sym/api/mobile/test", date: Self.date)
        let h = Dictionary(headers, uniquingKeysWith: { a, _ in a })
        let signature = try XCTUnwrap(h["Signature"]?.firstMatch("sha256withrsa\\(([^)]+)\\)")?[1])
        let signed = h["vCanonicalUrl"]! + h["Digest"]!.replacingOccurrences(of: "SHA-256=", with: "") + h["vDate"]!
        XCTAssertTrue(publicKey.isValidSHA256Signature(Data(base64Encoded: signature)!, for: Data(signed.utf8)))
        XCTAssertTrue(h["Signature"]!.hasPrefix("keyId=\"\(pair.publicHash),headers=\"vCanonicalUrl Digest vDate\""))
    }

    func testPublicHash() {
        // MD5("abc")
        XCTAssertEqual(HebeSigner.publicHash("abc"), "900150983cd24fb0d6963f7d28e17f72")
    }

    func testCanonicalUrl() throws {
        XCTAssertEqual(try HebeSigner.canonicalUrl(
            "https://lekcjaplus.vulcan.net.pl/powiatwulkanowy/000088/api/mobile/grade/byPupil?unitId=2&pupilId=1234&lastSyncDate=2026-09-01%2000%3A00%3A00"),
            "api%2fmobile%2fgrade%2fbypupil%3funitid%3d2%26pupilid%3d1234%26lastsyncdate%3d2026-09-01%252000%253a00%253a00")
        XCTAssertThrowsError(try HebeSigner.canonicalUrl("https://example.com/other"))
    }

    func testJavaURLEncode() {
        XCTAssertEqual(HebeSigner.javaURLEncode("a b+c/ż.-*_~"), "a+b%2Bc%2F%C5%BC.-*_%7E")
        XCTAssertEqual(VulcanHebe.queryString([("lastSyncDate", "2026-09-01 07:05:00"), ("box", "a b")]),
                       "lastSyncDate=2026-09-01%2007%3A05%3A00&box=a%20b")
    }

    func testRfc1123() {
        // dzień miesiąca bez zera wiodącego
        XCTAssertEqual(HebeSigner.rfc1123(Date(timeIntervalSince1970: 1612818309)), "Mon, 8 Feb 2021 21:05:09 GMT")
        XCTAssertEqual(HebeSigner.rfc1123(Date(timeIntervalSince1970: 0)), "Thu, 1 Jan 1970 00:00:00 GMT")
    }

    func testTimestampFormatted() {
        // format "yyyy-MM-dd hh:mm:ss" (12-godzinny, GMT) — jak na Androidzie
        XCTAssertEqual(VulcanHebe.timestampFormatted(Date(timeIntervalSince1970: 1612818309)), "2021-02-08 09:05:09")
        XCTAssertEqual(VulcanHebe.timestampFormatted(Date(timeIntervalSince1970: 0)), "1970-01-01 12:00:00")
        XCTAssertEqual(VulcanHebe.timestampFormatted(Self.date), "2021-02-18 04:36:53")
    }

    func testHebeValueSerialization() {
        let value: HebeValue = .object([
            ("Z", "a\"b\\c/ż\n"),
            ("A", 1),
            ("B", nil),
            ("C", .array([true, false, .string(nil), .int(5)])),
            ("D", .json(.object(["y": 1, "x": .string("t")]))),
            ("E", .json(.double(1.5))),
        ])
        XCTAssertEqual(value.serialized, "{\"Z\":\"a\\\"b\\\\c/ż\\n\",\"A\":1,\"B\":null,\"C\":[true,false,null,5],"
            + "\"D\":{\"x\":\"t\",\"y\":1},\"E\":1.5}")
        XCTAssertEqual(HebeValue.string("\u{01}").serialized, "\"\\u0001\"")
    }
}
