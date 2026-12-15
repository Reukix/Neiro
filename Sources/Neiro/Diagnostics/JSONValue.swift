import Foundation

/// A JSON value whose objects keep their keys in the order they're written, so the report reads top down
/// (JSONSerialization sorts them or shuffles them).
enum JSONValue: Sendable, ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    case string(String), number(Double), bool(Bool), null
    case array([JSONValue])
    case object([(String, JSONValue)])

    init(stringLiteral value: String) { self = .string(value) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, JSONValue)...) { self = .object(elements) }

    /// A property list value, as UserDefaults or JSONSerialization gives it; a dictionary's keys sorted.
    init(_ value: Any) {
        switch value {
        case let text as String: self = .string(text)
        case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID(): self = .bool(number.boolValue)
        case let number as NSNumber: self = .number(number.doubleValue)
        case let items as [Any]: self = .array(items.map(JSONValue.init))
        case let pairs as [String: Any]:
            self = .object(pairs.sorted { $0.key < $1.key }.map { ($0.key, JSONValue($0.value)) })
        default: self = .string("\(value)")
        }
    }

    static func int(_ value: Int) -> JSONValue { .number(Double(value)) }

    /// Pretty-printed, two spaces a level.
    func rendered(_ indent: String = "") -> String {
        let inner = indent + "  "
        switch self {
        case .string(let text): return Self.quoted(text)
        case .number(let number):
            return number.rounded() == number && abs(number) < 1e15 ? String(Int(number)) : String(number)
        case .bool(let bool): return String(bool)
        case .null: return "null"
        case .array(let items):
            guard !items.isEmpty else { return "[]" }
            return "[\n" + items.map { inner + $0.rendered(inner) }.joined(separator: ",\n") + "\n\(indent)]"
        case .object(let pairs):
            guard !pairs.isEmpty else { return "{}" }
            let members = pairs.map { inner + Self.quoted($0.0) + ": " + $0.1.rendered(inner) }
            return "{\n" + members.joined(separator: ",\n") + "\n\(indent)}"
        }
    }

    private static func quoted(_ text: String) -> String {
        let options: JSONSerialization.WritingOptions = [.fragmentsAllowed, .withoutEscapingSlashes]
        let data = try? JSONSerialization.data(withJSONObject: text, options: options)
        return data.flatMap { String(bytes: $0, encoding: .utf8) } ?? "\"\""
    }
}
