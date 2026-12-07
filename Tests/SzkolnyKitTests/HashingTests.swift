//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Wektory testowe skrótów (RFC 1321, FIPS 180, RFC 2202, RFC 4231) — sprawdzają zarówno
// CryptoKit (platformy Apple), jak i implementację w czystym Swifcie (Linux).
//

import XCTest
@testable import SzkolnyKit

final class HashingTests: XCTestCase {
    func testMD5() {
        XCTAssertEqual(Hashing.md5(Data()).hexString, "d41d8cd98f00b204e9800998ecf8427e")
        XCTAssertEqual("abc".md5, "900150983cd24fb0d6963f7d28e17f72")
        XCTAssertEqual("The quick brown fox jumps over the lazy dog".md5, "9e107d9d372bb6826bd81d3542a419d6")
        // dłuższy niż jeden blok
        XCTAssertEqual(String(repeating: "a", count: 1000).md5, "cabe45dcc9ae5b66ba86600cca6b8ba8")
    }

    func testSHA1() {
        XCTAssertEqual(Hashing.sha1(Data("abc".utf8)).hexString, "a9993e364706816aba3e25717850c26c9cd0d89d")
        XCTAssertEqual(Hashing.sha1(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)).hexString,
                       "84983e441c3bd26ebaae4aa1f95129e5e54670f1")
    }

    func testSHA256() {
        XCTAssertEqual(Hashing.sha256(Data()).hexString, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(Hashing.sha256(Data("abc".utf8)).hexString, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(Hashing.sha256(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)).hexString,
                       "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }

    func testHMAC() {
        // RFC 2202, przypadek 2
        XCTAssertEqual(Hashing.hmacSHA1(key: Data("Jefe".utf8), message: Data("what do ya want for nothing?".utf8)).hexString,
                       "effcdf6ae5eb2fa2d27416d5f184df9c259a7c79")
        // RFC 4231, przypadek 2
        XCTAssertEqual(Hashing.hmacSHA256(key: Data("Jefe".utf8), message: Data("what do ya want for nothing?".utf8)).hexString,
                       "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")
        // klucz dłuższy niż blok (RFC 2202, przypadek 6)
        XCTAssertEqual(Hashing.hmacSHA1(key: Data(repeating: 0xaa, count: 80),
                                        message: Data("Test Using Larger Than Block-Size Key - Hash Key First".utf8)).hexString,
                       "aa4ae5e15272d00e95705637ce8a3b55ed402112")
    }
}
