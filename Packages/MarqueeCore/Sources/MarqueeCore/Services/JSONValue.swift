import Foundation

/// A JSON document read loosely: the services Core talks to add and drop fields between versions, so
/// a record is probed by name instead of decoded into a fixed shape.
enum JSONValue: Decodable, Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int64.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .double(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    static func parse(_ data: Data) -> JSONValue? {
        try? JSONDecoder().decode(JSONValue.self, from: data)
    }

    subscript(key: String) -> JSONValue {
        if case .object(let fields) = self { return fields[key] ?? .null }
        return .null
    }

    var isObject: Bool { if case .object = self { true } else { false } }
    var isNull: Bool { if case .null = self { true } else { false } }
    var array: [JSONValue]? { if case .array(let items) = self { items } else { nil } }
    var items: [JSONValue] { array ?? [] }
    var string: String? { if case .string(let text) = self { text } else { nil } }
    var bool: Bool? { if case .bool(let flag) = self { flag } else { nil } }

    /// A whole number: an integer, or a float with no fraction.
    var integer: Int? {
        switch self {
        case .int(let n): Int(exactly: n)
        case .double(let d): d.rounded(.towardZero) == d && abs(d) <= 9_007_199_254_740_992 ? Int(d) : nil
        default: nil
        }
    }

    var double: Double? {
        switch self {
        case .int(let n): Double(n)
        case .double(let d): d
        default: nil
        }
    }

    /// Text, or "" when the field is missing or not text.
    var text: String { string ?? "" }
}
