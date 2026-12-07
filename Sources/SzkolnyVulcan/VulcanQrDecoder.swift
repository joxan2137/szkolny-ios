//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiednik `ui/login/qr/LoginVulcanQrDecoder.kt` (+ `Utils.VulcanQrEncryptionUtils`):
// dekodowanie kodu QR ze strony „Dostęp mobilny” (AES/ECB/PKCS5, Base64).
//

import Foundation
import SzkolnyKit
#if canImport(CommonCrypto)
import CommonCrypto
#endif

public enum VulcanQrDecoder {
    static let password = "tDVS4ykCBBAeN33h"

    /// Dekoduje zawartość kodu QR. Zwraca pola formularza logowania: `deviceToken`, `symbol`
    /// oraz `apiUrl` (adres API z kodu, np. `https://lekcjaplus.vulcan.net.pl/powiatwulkanowy/`).
    /// Pole do uzupełnienia przez użytkownika po zeskanowaniu: `devicePin`.
    public static func decode(_ content: String) -> [String: String]? {
        guard let text = decrypt(content),
              let match = text.firstMatch("CERT#(https?://.+?/([A-Za-z0-9_\\-]+))/mobile-api#([A-Za-z0-9]+)#ENDCERT"),
              match.count > 3 else { return nil }
        return [
            "deviceToken": match[3],
            "symbol": match[2],
            "apiUrl": match[1] + "/",
        ]
    }

    /// Klucz pola formularza, na którym należy ustawić fokus po zeskanowaniu kodu.
    public static let focusFieldName = "devicePin"

    /// Czy platforma obsługuje AES (systemowy CommonCrypto).
    public static var isSupported: Bool {
        #if canImport(CommonCrypto)
        return true
        #else
        return false
        #endif
    }

    static func decrypt(_ content: String) -> String? {
        guard let input = Data(base64Encoded: content, options: .ignoreUnknownCharacters),
              !input.isEmpty, input.count % 16 == 0,
              let output = aesECB(input, encrypt: false) else { return nil }
        return String(decoding: output, as: UTF8.self)
    }

    /// Szyfrowanie (do testów i ewentualnego generowania kodów).
    static func encrypt(_ text: String) -> String? {
        aesECB(Data(text.utf8), encrypt: true)?.base64EncodedString()
    }

    /// AES-128/ECB/PKCS#7 (`AES/ECB/PKCS5Padding` w Javie) — CommonCrypto.
    private static func aesECB(_ input: Data, encrypt: Bool) -> Data? {
        #if canImport(CommonCrypto)
        let key = [UInt8](password.utf8)
        let bytes = [UInt8](input)
        var output = [UInt8](repeating: 0, count: bytes.count + kCCBlockSizeAES128)
        var written = 0
        let status = CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                             CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                             key, key.count, nil, bytes, bytes.count, &output, output.count, &written)
        guard status == CCCryptorStatus(kCCSuccess) else { return nil }
        return Data(output.prefix(written))
        #else
        return nil
        #endif
    }
}
