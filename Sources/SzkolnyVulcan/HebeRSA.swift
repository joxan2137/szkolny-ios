//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//
// Klucze RSA dla API Hebe oparte na systemowym frameworku Security (SecKey).
// Security przechowuje klucze RSA w formacie PKCS#1, a Hebe (jak aplikacja na Androida) używa
// PKCS#8 (klucz prywatny) i X.509 SubjectPublicKeyInfo (klucz publiczny) — konwersja przez proste kodowanie DER.
//

import Foundation
#if canImport(Security)
import Security
#endif

public enum HebeRSAError: Error, CustomStringConvertible {
    case unsupportedPlatform
    case invalidKey
    case security(String)

    public var description: String {
        switch self {
        case .unsupportedPlatform: return "Klucze RSA są dostępne tylko na platformach Apple (framework Security)"
        case .invalidKey: return "Nieprawidłowy klucz RSA"
        case .security(let s): return "Błąd Security: \(s)"
        }
    }
}

/// Minimalne kodowanie / dekodowanie DER (tylko to, czego potrzebują klucze RSA).
enum DER {
    static let rsaAlgorithmIdentifier: [UInt8] = [0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00]

    static func length(_ n: Int) -> [UInt8] {
        if n < 0x80 { return [UInt8(n)] }
        var bytes: [UInt8] = []
        var v = n
        while v > 0 { bytes.insert(UInt8(v & 0xff), at: 0); v >>= 8 }
        return [0x80 | UInt8(bytes.count)] + bytes
    }

    static func tlv(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] { [tag] + length(content.count) + content }

    /// Elementy (tag, zawartość) na jednym poziomie.
    static func elements(_ bytes: [UInt8]) -> [(tag: UInt8, content: [UInt8])]? {
        var out: [(UInt8, [UInt8])] = []
        var i = 0
        while i < bytes.count {
            guard i + 1 < bytes.count else { return nil }
            let tag = bytes[i]
            var len = Int(bytes[i + 1])
            i += 2
            if len & 0x80 != 0 {
                let count = len & 0x7f
                guard count > 0, count <= 4, i + count <= bytes.count else { return nil }
                len = 0
                for _ in 0..<count { len = len << 8 | Int(bytes[i]); i += 1 }
            }
            guard len >= 0, i + len <= bytes.count else { return nil }
            out.append((tag, Array(bytes[i..<i + len])))
            i += len
        }
        return out
    }

    /// PKCS#1 RSAPrivateKey → PKCS#8 PrivateKeyInfo.
    static func pkcs8(fromPKCS1 key: [UInt8]) -> [UInt8] {
        tlv(0x30, [0x02, 0x01, 0x00] + rsaAlgorithmIdentifier + tlv(0x04, key))
    }

    /// PKCS#8 (lub PKCS#1) → PKCS#1 RSAPrivateKey.
    static func pkcs1Private(from der: [UInt8]) -> [UInt8]? {
        guard let outer = elements(der), outer.count == 1, outer[0].tag == 0x30,
              let inner = elements(outer[0].content), inner.count >= 2, inner[0].tag == 0x02 else { return nil }
        if inner[1].tag == 0x30 {
            // PrivateKeyInfo: wersja, AlgorithmIdentifier, OCTET STRING z kluczem PKCS#1
            guard inner.count >= 3, inner[2].tag == 0x04 else { return nil }
            return inner[2].content
        }
        // już PKCS#1 (wersja, moduł, wykładnik, …)
        return inner.count >= 9 ? der : nil
    }

    /// PKCS#1 RSAPublicKey → X.509 SubjectPublicKeyInfo.
    static func spki(fromPKCS1 key: [UInt8]) -> [UInt8] {
        tlv(0x30, rsaAlgorithmIdentifier + tlv(0x03, [0x00] + key))
    }

    /// Klucz publiczny (SubjectPublicKeyInfo) wyliczony z klucza prywatnego PKCS#8/PKCS#1
    /// (moduł i wykładnik publiczny są częścią klucza prywatnego — bez operacji kryptograficznych).
    static func spki(fromPrivate der: [UInt8]) -> [UInt8]? {
        guard let pkcs1 = pkcs1Private(from: der), let outer = elements(pkcs1), outer.count == 1,
              let fields = elements(outer[0].content), fields.count >= 3,
              fields[1].tag == 0x02, fields[2].tag == 0x02 else { return nil }
        let publicKey = tlv(0x30, tlv(0x02, fields[1].content) + tlv(0x02, fields[2].content))
        return spki(fromPKCS1: publicKey)
    }

    /// SubjectPublicKeyInfo (lub PKCS#1) → PKCS#1 RSAPublicKey.
    static func pkcs1Public(from der: [UInt8]) -> [UInt8]? {
        guard let outer = elements(der), outer.count == 1, outer[0].tag == 0x30,
              let inner = elements(outer[0].content), inner.count == 2 else { return nil }
        if inner[0].tag == 0x30, inner[1].tag == 0x03, inner[1].content.first == 0x00 {
            return Array(inner[1].content.dropFirst())
        }
        return inner[0].tag == 0x02 && inner[1].tag == 0x02 ? der : nil
    }
}

/// Klucz prywatny RSA (Security `SecKey`).
public final class HebePrivateKey: @unchecked Sendable {
    /// Czy platforma obsługuje operacje RSA.
    public static var isSupported: Bool {
        #if canImport(Security)
        return true
        #else
        return false
        #endif
    }

    #if canImport(Security)
    let key: SecKey

    init(key: SecKey) { self.key = key }
    #endif

    /// Generuje nowy klucz RSA 2048.
    public static func generate() throws -> HebePrivateKey {
        #if canImport(Security)
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw HebeRSAError.security(error.map { "\($0.takeRetainedValue())" } ?? "?")
        }
        return HebePrivateKey(key: key)
        #else
        throw HebeRSAError.unsupportedPlatform
        #endif
    }

    /// Wczytuje klucz z DER (PKCS#8 albo PKCS#1).
    public init(der: Data) throws {
        #if canImport(Security)
        guard let pkcs1 = DER.pkcs1Private(from: [UInt8](der)) else { throw HebeRSAError.invalidKey }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(Data(pkcs1) as CFData, attributes as CFDictionary, &error) else {
            throw HebeRSAError.invalidKey
        }
        self.key = key
        #else
        throw HebeRSAError.unsupportedPlatform
        #endif
    }

    /// Klucz prywatny jako DER PKCS#8.
    public func pkcs8DER() throws -> Data {
        #if canImport(Security)
        var error: Unmanaged<CFError>?
        guard let data = SecKeyCopyExternalRepresentation(key, &error) as Data? else {
            throw HebeRSAError.security(error.map { "\($0.takeRetainedValue())" } ?? "?")
        }
        return Data(DER.pkcs8(fromPKCS1: [UInt8](data)))
        #else
        throw HebeRSAError.unsupportedPlatform
        #endif
    }

    /// Klucz publiczny.
    public func publicKey() throws -> HebePublicKey {
        #if canImport(Security)
        guard let pub = SecKeyCopyPublicKey(key) else { throw HebeRSAError.invalidKey }
        return HebePublicKey(key: pub)
        #else
        throw HebeRSAError.unsupportedPlatform
        #endif
    }

    /// Podpis RSASSA-PKCS1-v1_5 z SHA-256 (`SHA256withRSA`).
    public func signSHA256(_ message: Data) throws -> Data {
        #if canImport(Security)
        var error: Unmanaged<CFError>?
        guard let sig = SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, &error) as Data? else {
            throw HebeRSAError.security(error.map { "\($0.takeRetainedValue())" } ?? "?")
        }
        return sig
        #else
        throw HebeRSAError.unsupportedPlatform
        #endif
    }
}

/// Klucz publiczny RSA (Security `SecKey`).
public final class HebePublicKey: @unchecked Sendable {
    #if canImport(Security)
    let key: SecKey

    init(key: SecKey) { self.key = key }
    #endif

    /// Wczytuje klucz z DER (X.509 SubjectPublicKeyInfo albo PKCS#1).
    public init(der: Data) throws {
        #if canImport(Security)
        guard let pkcs1 = DER.pkcs1Public(from: [UInt8](der)) else { throw HebeRSAError.invalidKey }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(Data(pkcs1) as CFData, attributes as CFDictionary, &error) else {
            throw HebeRSAError.invalidKey
        }
        self.key = key
        #else
        throw HebeRSAError.unsupportedPlatform
        #endif
    }

    /// Klucz jako DER X.509 SubjectPublicKeyInfo.
    public func spkiDER() throws -> Data {
        #if canImport(Security)
        var error: Unmanaged<CFError>?
        guard let data = SecKeyCopyExternalRepresentation(key, &error) as Data? else {
            throw HebeRSAError.security(error.map { "\($0.takeRetainedValue())" } ?? "?")
        }
        return Data(DER.spki(fromPKCS1: [UInt8](data)))
        #else
        throw HebeRSAError.unsupportedPlatform
        #endif
    }

    /// Rozmiar klucza w bitach.
    public var keySizeInBits: Int {
        #if canImport(Security)
        return SecKeyGetBlockSize(key) * 8
        #else
        return 0
        #endif
    }

    /// Weryfikacja podpisu RSASSA-PKCS1-v1_5 z SHA-256.
    public func isValidSHA256Signature(_ signature: Data, for message: Data) -> Bool {
        #if canImport(Security)
        var error: Unmanaged<CFError>?
        return SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, signature as CFData, &error)
        #else
        return false
        #endif
    }
}
