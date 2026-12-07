//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiednik `ui/login/qr/LoginVulcanQrDecoder.kt` (+ `Utils.VulcanQrEncryptionUtils`):
// dekodowanie kodu QR ze strony „Dostęp mobilny” (AES/ECB/PKCS5, Base64).
//

import Foundation
import Crypto
import _CryptoExtras
import SzkolnyKit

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

    static func decrypt(_ content: String) -> String? {
        guard let input = Data(base64Encoded: content, options: .ignoreUnknownCharacters),
              !input.isEmpty, input.count % 16 == 0 else { return nil }
        let key = SymmetricKey(data: Data(password.utf8))
        var output: [UInt8] = []
        output.reserveCapacity(input.count)
        let bytes = [UInt8](input)
        var offset = 0
        while offset < bytes.count {
            var block = Array(bytes[offset..<offset + 16])
            do { try AES.inversePermute(&block, key: key) } catch { return nil }
            output += block
            offset += 16
        }
        guard let pad = output.last, pad >= 1, pad <= 16, output.suffix(Int(pad)).allSatisfy({ $0 == pad }) else {
            return nil
        }
        output.removeLast(Int(pad))
        return String(decoding: output, as: UTF8.self)
    }

    /// Szyfrowanie (do testów i ewentualnego generowania kodów).
    static func encrypt(_ text: String) -> String? {
        var bytes = [UInt8](text.utf8)
        let pad = 16 - bytes.count % 16
        bytes += [UInt8](repeating: UInt8(pad), count: pad)
        let key = SymmetricKey(data: Data(password.utf8))
        var output: [UInt8] = []
        var offset = 0
        while offset < bytes.count {
            var block = Array(bytes[offset..<offset + 16])
            do { try AES.permute(&block, key: key) } catch { return nil }
            output += block
            offset += 16
        }
        return Data(output).base64EncodedString()
    }
}
