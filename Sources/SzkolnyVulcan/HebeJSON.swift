//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Wartość JSON z zachowaną kolejnością kluczy — treść zapytań Hebe jest podpisywana (nagłówek `Digest`),
// więc serializacja musi być deterministyczna; kolejność kluczy odpowiada obiektom Gson z Androida.
//

import Foundation
import SzkolnyKit

indirect enum HebeValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByNilLiteral {
    case json(JSON)
    case object([(String, HebeValue)])
    case array([HebeValue])

    init(stringLiteral value: String) { self = .json(.string(value)) }
    init(integerLiteral value: Int64) { self = .json(.int(value)) }
    init(booleanLiteral value: Bool) { self = .json(.bool(value)) }
    init(nilLiteral: ()) { self = .json(.null) }

    static func string(_ s: String?) -> HebeValue { .json(JSON(s)) }
    static func int(_ i: Int64?) -> HebeValue { .json(JSON(i)) }

    /// Serializacja w stylu `JsonElement.toString()` z Gson (bez spacji, bez escapowania `/`).
    var serialized: String {
        var out = ""
        write(to: &out)
        return out
    }

    func write(to out: inout String) {
        switch self {
        case .json(let j): HebeValue.write(j, to: &out)
        case .object(let pairs):
            out += "{"
            for (i, (k, v)) in pairs.enumerated() {
                if i > 0 { out += "," }
                HebeValue.writeString(k, to: &out)
                out += ":"
                v.write(to: &out)
            }
            out += "}"
        case .array(let items):
            out += "["
            for (i, v) in items.enumerated() {
                if i > 0 { out += "," }
                v.write(to: &out)
            }
            out += "]"
        }
    }

    static func write(_ json: JSON, to out: inout String) {
        switch json {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .int(let i): out += String(i)
        case .double(let d):
            if d.isFinite { out += "\(d)" } else { out += "null" }
        case .string(let s): writeString(s, to: &out)
        case .array(let a):
            out += "["
            for (i, v) in a.enumerated() {
                if i > 0 { out += "," }
                write(v, to: &out)
            }
            out += "]"
        case .object(let o):
            // brak kolejności w `JSON.object` — sortujemy klucze dla determinizmu
            out += "{"
            for (i, k) in o.keys.sorted().enumerated() {
                if i > 0 { out += "," }
                writeString(k, to: &out)
                out += ":"
                write(o[k] ?? .null, to: &out)
            }
            out += "}"
        }
    }

    static func writeString(_ s: String, to out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case "\u{2028}": out += "\\u2028"
            case "\u{2029}": out += "\\u2029"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
    }
}
