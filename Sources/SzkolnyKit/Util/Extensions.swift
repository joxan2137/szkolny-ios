//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation
import Crypto

// MARK: - Tekst

public extension String {
    /// Usuwa nadmiarowe białe znaki (wiele spacji → jedna, przycięcie).
    func fixWhiteSpaces() -> String {
        var out = ""
        var wasWhite = true
        for c in self {
            if c.isWhitespace {
                if !wasWhite {
                    out.append(" ")
                    wasWhite = true
                }
            } else {
                out.append(c)
                wasWhite = false
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Normalizuje imię i nazwisko: białe znaki, wielkość liter.
    func fixName() -> String {
        fixWhiteSpaces().split(separator: " ").map { part -> String in
            part.split(separator: "-", omittingEmptySubsequences: false).map { p in
                guard let first = p.first else { return String(p) }
                return String(first).uppercased() + p.dropFirst().lowercased()
            }.joined(separator: "-")
        }.joined(separator: " ")
    }

    /// Inicjały (np. „Jan Kowalski” → „JK”).
    func nameInitials() -> String {
        split(separator: " ").compactMap { $0.first.map { String($0).uppercased() } }.prefix(2).joined()
    }

    /// `nil`, jeśli tekst jest pusty.
    var notEmptyOrNil: String? { isEmpty ? nil : self }
    /// `nil`, jeśli tekst jest pusty lub zawiera tylko białe znaki.
    var notBlankOrNil: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }

    /// Suma kontrolna CRC32 (jak `java.util.zip.CRC32`).
    var crc32: Int64 { Int64(CRC32.checksum(Data(utf8))) }

    var md5: String { Insecure.MD5.hash(data: Data(utf8)).map { String(format: "%02x", $0) }.joined() }
    var sha1Hex: String { Insecure.SHA1.hash(data: Data(utf8)).map { String(format: "%02x", $0) }.joined() }
    var sha256Hex: String { SHA256.hash(data: Data(utf8)).map { String(format: "%02x", $0) }.joined() }

    /// Pierwsze dopasowanie wyrażenia regularnego — zwraca grupy (indeks 0 = całe dopasowanie).
    func firstMatch(_ pattern: String, options: NSRegularExpression.Options = []) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let ns = self as NSString
        guard let m = re.firstMatch(in: self, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }

    /// Wszystkie dopasowania wyrażenia regularnego — każde jako lista grup.
    func allMatches(_ pattern: String, options: NSRegularExpression.Options = []) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let ns = self as NSString
        return re.matches(in: self, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }
    }

    func replacingRegex(_ pattern: String, with template: String, options: NSRegularExpression.Options = []) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return self }
        let ns = self as NSString
        return re.stringByReplacingMatches(in: self, range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }

    func matches(_ pattern: String, options: NSRegularExpression.Options = []) -> Bool {
        firstMatch(pattern, options: options) != nil
    }

    /// Dekoduje encje HTML (`&amp;`, `&#243;`, `&oacute;` …).
    var htmlDecoded: String { HTML.decodeEntities(self) }

    /// Usuwa znaczniki HTML, zamieniając `<br>` i `</p>` na nowe linie.
    var htmlToPlainText: String { HTML.toPlainText(self) }

    func substringAfter(_ delimiter: String) -> String {
        guard let r = range(of: delimiter) else { return self }
        return String(self[r.upperBound...])
    }

    func substringBefore(_ delimiter: String) -> String {
        guard let r = range(of: delimiter) else { return self }
        return String(self[..<r.lowerBound])
    }

    func substringAfterLast(_ delimiter: String) -> String {
        guard let r = range(of: delimiter, options: .backwards) else { return self }
        return String(self[r.upperBound...])
    }

    func substringBeforeLast(_ delimiter: String) -> String {
        guard let r = range(of: delimiter, options: .backwards) else { return self }
        return String(self[..<r.lowerBound])
    }

    var urlDecoded: String { removingPercentEncoding ?? self }
    var urlEncoded: String { HTTPRequest.percentEncode(self) }
}

public extension Data {
    var base64URLEncodedString: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}

// MARK: - CRC32

public enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    public static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for b in data {
            crc = table[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

// MARK: - Kolory

public enum Colors {
    /// Kolor przedmiotu wyznaczony z nazwy (jak w aplikacji na Androida).
    public static func fromName(_ name: String?) -> Int {
        let i = (name ?? "").crc32
        let palette: [Int: UInt32] = [
            13: 0xffF44336, 4: 0xffF50057, 2: 0xffD500F9, 9: 0xff6200EA, 5: 0xffFFAB00, 1: 0xff304FFE,
            6: 0xff40C4FF, 14: 0xff26A69A, 15: 0xff00C853, 7: 0xffFFD600, 3: 0xffFF3D00, 8: 0xffDD2C00,
            10: 0xff795548, 12: 0xff2979FF, 11: 0xffFF6D00,
        ]
        let idx = Int(i / 10 % 16 + 1)
        return Int(Int32(bitPattern: palette[idx] ?? 0xff64DD17))
    }

    /// Kolor z nazwy CSS lub zapisu `#rrggbb`.
    public static func fromCss(_ name: String) -> Int? {
        let n = name.trimmingCharacters(in: .whitespaces).lowercased()
        if n.hasPrefix("#") {
            var hex = String(n.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard let v = UInt32(hex, radix: 16) else { return nil }
            return Int(Int32(bitPattern: hex.count == 8 ? v : (0xff000000 | v)))
        }
        let named: [String: UInt32] = [
            "red": 0xffff0000, "green": 0xff008000, "blue": 0xff0000ff, "violet": 0xffee82ee, "brown": 0xffa52a2a,
            "orange": 0xffffa500, "black": 0xff000000, "white": 0xffffffff, "gray": 0xff808080, "grey": 0xff808080,
            "yellow": 0xffffff00, "purple": 0xff800080, "pink": 0xffffc0cb, "navy": 0xff000080, "lime": 0xff00ff00,
            "olive": 0xff808000, "maroon": 0xff800000, "teal": 0xff008080, "aqua": 0xff00ffff, "fuchsia": 0xffff00ff,
            "silver": 0xffc0c0c0,
        ]
        return named[n].map { Int(Int32(bitPattern: $0)) }
    }

    /// Składowe RGB (0…1) z liczby ARGB.
    public static func rgb(_ argb: Int) -> (r: Double, g: Double, b: Double, a: Double) {
        let v = UInt32(truncatingIfNeeded: argb)
        let a = Double((v >> 24) & 0xff) / 255
        return (Double((v >> 16) & 0xff) / 255, Double((v >> 8) & 0xff) / 255, Double(v & 0xff) / 255, a == 0 ? 1 : a)
    }

    public static func argb(_ rgb: UInt32) -> Int { Int(Int32(bitPattern: 0xff000000 | rgb)) }
}

// MARK: - HTML

public enum HTML {
    static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00a0}",
        "oacute": "ó", "Oacute": "Ó", "aogon": "ą", "Aogon": "Ą", "eogon": "ę", "Eogon": "Ę",
        "sacute": "ś", "Sacute": "Ś", "cacute": "ć", "Cacute": "Ć", "nacute": "ń", "Nacute": "Ń",
        "zacute": "ź", "Zacute": "Ź", "zdot": "ż", "Zdot": "Ż", "lstrok": "ł", "Lstrok": "Ł",
        "ndash": "–", "mdash": "—", "hellip": "…", "bdquo": "„", "rdquo": "”", "ldquo": "“",
        "rsquo": "’", "lsquo": "‘", "bull": "•", "copy": "©", "reg": "®", "deg": "°", "euro": "€",
        "laquo": "«", "raquo": "»", "middot": "·", "times": "×", "shy": "",
    ]

    public static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var result = ""
        var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            if c == "&", let semi = s[i...].prefix(12).firstIndex(of: ";") {
                let entity = String(s[s.index(after: i)..<semi])
                var replacement: String?
                if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
                    if let v = UInt32(entity.dropFirst(2), radix: 16), let u = Unicode.Scalar(v) { replacement = String(Character(u)) }
                } else if entity.hasPrefix("#") {
                    if let v = UInt32(entity.dropFirst()), let u = Unicode.Scalar(v) { replacement = String(Character(u)) }
                } else {
                    replacement = namedEntities[entity]
                }
                if let replacement {
                    result += replacement
                    i = s.index(after: semi)
                    continue
                }
            }
            result.append(c)
            i = s.index(after: i)
        }
        return result
    }

    public static func toPlainText(_ html: String) -> String {
        var s = html
        s = s.replacingRegex("(?i)<br\\s*/?>", with: "\n")
        s = s.replacingRegex("(?i)</p>|</div>|</li>|</tr>|</h[1-6]>", with: "\n")
        s = s.replacingRegex("(?i)<li[^>]*>", with: "• ")
        s = s.replacingRegex("(?s)<(script|style)[^>]*>.*?</\\1>", with: "")
        s = s.replacingRegex("<[^>]+>", with: "")
        s = decodeEntities(s)
        s = s.replacingOccurrences(of: "\u{00a0}", with: " ")
        s = s.replacingRegex("\n{3,}", with: "\n\n")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Kolekcje

public extension Array {
    subscript(safe index: Int) -> Element? {
        index >= 0 && index < count ? self[index] : nil
    }
}

public extension Sequence {
    /// Jak `singleOrNull` w Kotlinie.
    func singleOrNil(where predicate: (Element) -> Bool) -> Element? {
        var found: Element?
        for e in self where predicate(e) {
            if found != nil { return nil }
            found = e
        }
        return found
    }
}

/// Bieżący czas w milisekundach.
public func currentTimeMillis() -> Int64 { Int64(Foundation.Date().timeIntervalSince1970 * 1000) }
