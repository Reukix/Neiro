import Foundation

/// A parsed JSON value. InnerTube's renderer trees change shape too often for `Codable`
/// models, so pages are read by walking paths: `json["a"]["b"][0]` is `.null` wherever the
/// path breaks, never a crash.
enum JSON: Sendable, Hashable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])

    init(data: Data) throws {
        self = try JSONDecoder().decode(JSON.self, from: data)
    }

    func data() throws -> Data {
        try JSONEncoder().encode(self)
    }

    subscript(key: String) -> JSON {
        if case .object(let o) = self { o[key] ?? .null } else { .null }
    }

    subscript(index: Int) -> JSON {
        if case .array(let a) = self, a.indices.contains(index) { a[index] } else { .null }
    }

    var isNull: Bool { self == .null }

    var string: String? {
        if case .string(let s) = self { s } else { nil }
    }

    var bool: Bool? {
        if case .bool(let b) = self { b } else { nil }
    }

    /// A number, or a string holding one: InnerTube writes many numbers as strings
    /// (`"contentLength": "5736965"`).
    var double: Double? {
        switch self {
        case .number(let n): n
        case .string(let s): Double(s)
        default: nil
        }
    }

    var int: Int? { double.flatMap { Int(exactly: $0.rounded(.towardZero)) } }

    /// The elements, or none when this isn't an array.
    var array: [JSON] {
        if case .array(let a) = self { a } else { [] }
    }

    var object: [String: JSON]? {
        if case .object(let o) = self { o } else { nil }
    }
}

extension JSON: Codable {
    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([JSON].self) {
            self = .array(a)
        } else {
            self = .object(try c.decode([String: JSON].self))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

// Literals, so request bodies read like the JSON they become.
extension JSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(arrayLiteral elements: JSON...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, JSON)...) {
        self = .object(Dictionary(elements) { _, last in last })
    }
}
