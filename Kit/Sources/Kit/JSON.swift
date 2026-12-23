import Foundation

/// JSON mit nachsichtigem Zugriff: Fehlende Felder ergeben leere Werte.
public enum JSON: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSON]), object([String: JSON])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSON].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSON].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): if let i = Int(exactly: v) { try c.encode(i) } else { try c.encode(v) }
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    public init?(data: Data) {
        guard let v = try? JSONDecoder().decode(JSON.self, from: data) else { return nil }
        self = v
    }

    public var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    public subscript(key: String) -> JSON {
        get { if case .object(let o) = self { return o[key] ?? .null }; return .null }
        set {
            var o: [String: JSON] = [:]
            if case .object(let old) = self { o = old }
            o[key] = newValue
            self = .object(o)
        }
    }

    public var exists: Bool { self != .null }
    public var str: String {
        switch self {
        case .string(let v): return v
        case .number(let v): return Int(exactly: v).map(String.init) ?? String(v)
        default: return ""
        }
    }
    public var int: Int? { if case .number(let v) = self { return Int(exactly: v) }; return nil }
    public var bool: Bool { if case .bool(let v) = self { return v }; return false }
    public var list: [JSON] { if case .array(let v) = self { return v }; return [] }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral, ExpressibleByNilLiteral, ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(nilLiteral: ()) { self = .null }
    public init(dictionaryLiteral elements: (String, JSON)...) { self = .object(Dictionary(elements, uniquingKeysWith: { $1 })) }
    public init(arrayLiteral elements: JSON...) { self = .array(elements) }
    public init(_ v: String) { self = .string(v) }
    public init(_ v: Int) { self = .number(Double(v)) }
    public init(_ v: Bool) { self = .bool(v) }
}
