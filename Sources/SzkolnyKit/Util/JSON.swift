//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation

/// Dynamiczna wartość JSON, z wygodnymi (tolerancyjnymi) akcesorami wzorowanymi
/// na rozszerzeniach `JsonObject.getString(...)` itd. z aplikacji na Androida.
public enum JSON: Hashable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])

    // MARK: Parsowanie / serializacja

    public static func parse(_ data: Data) throws -> JSON {
        try JSONDecoder().decode(JSON.self, from: data)
    }

    public static func parse(_ string: String) throws -> JSON {
        try parse(Data(string.utf8))
    }

    public func serialized(pretty: Bool = false) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.withoutEscapingSlashes]
        return (try? encoder.encode(self)) ?? Data("null".utf8)
    }

    public func serializedString(pretty: Bool = false) -> String {
        String(decoding: serialized(pretty: pretty), as: UTF8.self)
    }

    // MARK: Dostęp

    public subscript(key: String) -> JSON? {
        get {
            if case .object(let o) = self { return o[key] }
            return nil
        }
        set {
            if case .object(var o) = self {
                o[key] = newValue
                self = .object(o)
            }
        }
    }

    public subscript(index: Int) -> JSON? {
        if case .array(let a) = self, index >= 0, index < a.count { return a[index] }
        return nil
    }

    public var isNull: Bool { if case .null = self { return true } else { return false } }

    public var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .double(let d):
            if d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }
            return String(d)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    public var int64Value: Int64? {
        switch self {
        case .int(let i): return i
        case .double(let d): return d.isFinite ? Int64(d) : nil
        case .string(let s): return Int64(s.trimmingCharacters(in: .whitespaces)) ?? Double(s.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite ? Int64($0) : nil }
        case .bool(let b): return b ? 1 : 0
        default: return nil
        }
    }

    public var intValue: Int? { int64Value.map { Int(truncatingIfNeeded: $0) } }

    public var doubleValue: Double? {
        switch self {
        case .int(let i): return Double(i)
        case .double(let d): return d
        case .string(let s): return Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        case .bool(let b): return b ? 1 : 0
        default: return nil
        }
    }

    public var floatValue: Float? { doubleValue.map { Float($0) } }

    public var boolValue: Bool? {
        switch self {
        case .bool(let b): return b
        case .int(let i): return i != 0
        case .double(let d): return d != 0
        case .string(let s):
            switch s.lowercased() {
            case "true", "1", "yes", "t": return true
            case "false", "0", "no", "f", "": return false
            default: return nil
            }
        default: return nil
        }
    }

    public var objectValue: [String: JSON]? {
        if case .object(let o) = self { return o }
        return nil
    }

    public var arrayValue: [JSON]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public var isObject: Bool { objectValue != nil }
    public var isArray: Bool { arrayValue != nil }

    // MARK: Akcesory w stylu Androida (`json.getString("Key")`)

    public func getString(_ key: String) -> String? { self[key]?.stringValue }
    public func getInt(_ key: String) -> Int? { self[key]?.intValue }
    public func getLong(_ key: String) -> Int64? { self[key]?.int64Value }
    public func getFloat(_ key: String) -> Float? { self[key]?.floatValue }
    public func getDouble(_ key: String) -> Double? { self[key]?.doubleValue }
    public func getBoolean(_ key: String) -> Bool? { self[key]?.boolValue }
    public func getJsonObject(_ key: String) -> JSON? {
        guard let v = self[key], v.isObject else { return nil }
        return v
    }
    public func getJsonArray(_ key: String) -> [JSON]? { self[key]?.arrayValue }

    public func getString(_ key: String, default def: String) -> String { getString(key) ?? def }
    public func getInt(_ key: String, default def: Int) -> Int { getInt(key) ?? def }
    public func getLong(_ key: String, default def: Int64) -> Int64 { getLong(key) ?? def }
    public func getBoolean(_ key: String, default def: Bool) -> Bool { getBoolean(key) ?? def }

    /// Klucze obiektu (puste dla innych typów).
    public var keys: [String] { objectValue.map { Array($0.keys) } ?? [] }

    /// Pusty obiekt.
    public static var emptyObject: JSON { .object([:]) }

    /// Ustawienie wartości w obiekcie (gdy `self` nie jest obiektem — staje się nim).
    public mutating func set(_ key: String, _ value: JSON?) {
        var o = objectValue ?? [:]
        o[key] = value
        self = .object(o)
    }
}

// MARK: - Codable

extension JSON: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? c.decode(Int64.self) {
            self = .int(i)
        } else if let d = try? c.decode(Double.self) {
            self = .double(d)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let o = try? c.decode([String: JSON].self) {
            self = .object(o)
        } else if let a = try? c.decode([JSON].self) {
            self = .array(a)
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .int(let i): try c.encode(i)
        case .double(let d): try c.encode(d)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

// MARK: - Literały

extension JSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
                ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral,
                ExpressibleByNilLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int64) { self = .int(value) }
    public init(floatLiteral value: Double) { self = .double(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral elements: JSON...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, JSON)...) {
        var o: [String: JSON] = [:]
        for (k, v) in elements { o[k] = v }
        self = .object(o)
    }
    public init(nilLiteral: ()) { self = .null }
}

public extension JSON {
    init(_ value: String?) { self = value.map { .string($0) } ?? .null }
    init(_ value: Int?) { self = value.map { .int(Int64($0)) } ?? .null }
    init(_ value: Int64?) { self = value.map { .int($0) } ?? .null }
    init(_ value: Double?) { self = value.map { .double($0) } ?? .null }
    init(_ value: Bool?) { self = value.map { .bool($0) } ?? .null }
}

/// Słownik danych logowania / danych profilu (`loginStore.data`, `profile.studentData`).
public typealias JSONDict = [String: JSON]

public extension Dictionary where Key == String, Value == JSON {
    func getString(_ key: String) -> String? { self[key]?.stringValue }
    func getInt(_ key: String) -> Int? { self[key]?.intValue }
    func getLong(_ key: String) -> Int64? { self[key]?.int64Value }
    func getFloat(_ key: String) -> Float? { self[key]?.floatValue }
    func getDouble(_ key: String) -> Double? { self[key]?.doubleValue }
    func getBoolean(_ key: String) -> Bool? { self[key]?.boolValue }
    func getJsonObject(_ key: String) -> JSON? {
        guard let v = self[key], v.isObject else { return nil }
        return v
    }
    func getJsonArray(_ key: String) -> [JSON]? { self[key]?.arrayValue }

    /// Ustawia wartość lub usuwa klucz, gdy `value == nil`.
    mutating func put(_ key: String, _ value: String?) { self[key] = value.map { .string($0) } }
    mutating func put(_ key: String, _ value: Int?) { self[key] = value.map { .int(Int64($0)) } }
    mutating func put(_ key: String, _ value: Int64?) { self[key] = value.map { .int($0) } }
    mutating func put(_ key: String, _ value: Double?) { self[key] = value.map { .double($0) } }
    mutating func put(_ key: String, _ value: Bool?) { self[key] = value.map { .bool($0) } }
    mutating func put(_ key: String, _ value: JSON?) { self[key] = value }
}
