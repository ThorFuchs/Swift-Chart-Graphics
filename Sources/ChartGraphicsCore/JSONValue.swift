// SPDX-License-Identifier: Apache-2.0
import Foundation

/// JSON with explicit bounds. Duplicate keys, trailing text and numbers outside the finite range are errors.
public enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public struct Limits: Sendable {
        public var bytes: Int
        public var depth: Int
        public var values: Int
        public init(bytes: Int = 8 << 20, depth: Int = 16, values: Int = 400_000) {
            self.bytes = bytes
            self.depth = depth
            self.values = values
        }
    }

    public init(parsing data: Data, limits: Limits = Limits()) throws {
        guard data.count <= limits.bytes else {
            throw ChartIssue(.limit, "\(data.count) bytes exceed the limit of \(limits.bytes)")
        }
        var parser = Parser(bytes: [UInt8](data), limits: limits)
        self = try parser.document()
    }

    public subscript(key: String) -> JSONValue? {
        if case .object(let members) = self { members[key] } else { nil }
    }
    public var stringValue: String? { if case .string(let s) = self { s } else { nil } }
    public var numberValue: Double? { if case .number(let n) = self { n } else { nil } }
    public var boolValue: Bool? { if case .bool(let b) = self { b } else { nil } }
    public var arrayValue: [JSONValue]? { if case .array(let a) = self { a } else { nil } }
    public var objectValue: [String: JSONValue]? { if case .object(let o) = self { o } else { nil } }

    var typeName: String {
        switch self {
        case .null: "null"
        case .bool: "boolean"
        case .number(let n): n == n.rounded() && abs(n) < 9e15 ? "integer" : "number"
        case .string: "string"
        case .array: "array"
        case .object: "object"
        }
    }

    private struct Parser {
        let bytes: [UInt8]
        let limits: Limits
        var at = 0
        var count = 0

        init(bytes: [UInt8], limits: Limits) {
            self.bytes = bytes
            self.limits = limits
        }

        func fail(_ message: String) -> ChartIssue { ChartIssue(.malformed, "\(message) at byte \(at)") }

        mutating func document() throws -> JSONValue {
            let value = try parse(depth: 0)
            skip()
            guard at == bytes.count else { throw fail("unexpected text after the document") }
            return value
        }

        mutating func skip() {
            while at < bytes.count, [0x20, 0x0A, 0x0D, 0x09].contains(bytes[at]) { at += 1 }
        }

        mutating func take(_ byte: UInt8) -> Bool {
            skip()
            guard at < bytes.count, bytes[at] == byte else { return false }
            at += 1
            return true
        }

        mutating func parse(depth: Int) throws -> JSONValue {
            count += 1
            guard depth <= limits.depth else { throw ChartIssue(.limit, "nesting exceeds \(limits.depth) levels") }
            guard count <= limits.values else { throw ChartIssue(.limit, "more than \(limits.values) values") }
            skip()
            guard at < bytes.count else { throw fail("unexpected end") }
            switch bytes[at] {
            case UInt8(ascii: "{"):
                at += 1
                var members: [String: JSONValue] = [:]
                if take(UInt8(ascii: "}")) { return .object(members) }
                repeat {
                    skip()
                    let key = try string()
                    guard take(UInt8(ascii: ":")) else { throw fail("expected ':'") }
                    let value = try parse(depth: depth + 1)
                    guard members.updateValue(value, forKey: key) == nil else { throw fail("duplicate key '\(key)'") }
                } while take(UInt8(ascii: ","))
                guard take(UInt8(ascii: "}")) else { throw fail("expected '}'") }
                return .object(members)
            case UInt8(ascii: "["):
                at += 1
                var items: [JSONValue] = []
                if take(UInt8(ascii: "]")) { return .array(items) }
                repeat { items.append(try parse(depth: depth + 1)) } while take(UInt8(ascii: ","))
                guard take(UInt8(ascii: "]")) else { throw fail("expected ']'") }
                return .array(items)
            case UInt8(ascii: "\""): return .string(try string())
            case UInt8(ascii: "t"): return try word("true", .bool(true))
            case UInt8(ascii: "f"): return try word("false", .bool(false))
            case UInt8(ascii: "n"): return try word("null", .null)
            default: return try number()
            }
        }

        mutating func word(_ text: String, _ value: JSONValue) throws -> JSONValue {
            let expected = Array(text.utf8)
            guard at + expected.count <= bytes.count, Array(bytes[at..<at + expected.count]) == expected else {
                throw fail("unexpected token")
            }
            at += expected.count
            return value
        }

        mutating func number() throws -> JSONValue {
            let start = at
            func digit() -> Bool { at < bytes.count && (0x30...0x39).contains(bytes[at]) }
            if at < bytes.count, bytes[at] == UInt8(ascii: "-") { at += 1 }
            guard digit() else { throw fail("unexpected token") }
            if bytes[at] == 0x30 {
                at += 1
                if digit() { throw fail("leading zero") }
            } else {
                while digit() { at += 1 }
            }
            if at < bytes.count, bytes[at] == UInt8(ascii: ".") {
                at += 1
                guard digit() else { throw fail("expected a digit") }
                while digit() { at += 1 }
            }
            if at < bytes.count, bytes[at] | 0x20 == UInt8(ascii: "e") {
                at += 1
                if at < bytes.count, bytes[at] == UInt8(ascii: "+") || bytes[at] == UInt8(ascii: "-") { at += 1 }
                guard digit() else { throw fail("expected a digit") }
                while digit() { at += 1 }
            }
            guard let value = Double(String(decoding: bytes[start..<at], as: UTF8.self)), value.isFinite else {
                throw fail("number outside the finite range")
            }
            return .number(value == 0 ? 0 : value)
        }

        mutating func string() throws -> String {
            guard at < bytes.count, bytes[at] == UInt8(ascii: "\"") else { throw fail("expected a string") }
            at += 1
            var out: [UInt8] = []
            while at < bytes.count {
                let byte = bytes[at]
                at += 1
                switch byte {
                case UInt8(ascii: "\""):
                    guard let text = String(validating: out, as: UTF8.self) else { throw fail("invalid UTF-8") }
                    return text
                case 0..<0x20: throw fail("control character in a string")
                case UInt8(ascii: "\\"):
                    guard at < bytes.count else { throw fail("unexpected end") }
                    let escape = bytes[at]
                    at += 1
                    switch escape {
                    case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): out.append(escape)
                    case UInt8(ascii: "b"): out.append(8)
                    case UInt8(ascii: "f"): out.append(12)
                    case UInt8(ascii: "n"): out.append(10)
                    case UInt8(ascii: "r"): out.append(13)
                    case UInt8(ascii: "t"): out.append(9)
                    case UInt8(ascii: "u"):
                        var code = try hex()
                        if (0xD800..<0xDC00).contains(code) {
                            guard at + 1 < bytes.count, bytes[at] == UInt8(ascii: "\\"), bytes[at + 1] == UInt8(ascii: "u")
                            else { throw fail("unpaired surrogate") }
                            at += 2
                            let low = try hex()
                            guard (0xDC00..<0xE000).contains(low) else { throw fail("unpaired surrogate") }
                            code = 0x10000 + (code - 0xD800) << 10 + (low - 0xDC00)
                        }
                        guard let scalar = Unicode.Scalar(code) else { throw fail("unpaired surrogate") }
                        out.append(contentsOf: Array(String(Character(scalar)).utf8))
                    default: throw fail("unknown escape")
                    }
                default: out.append(byte)
                }
            }
            throw fail("unterminated string")
        }

        mutating func hex() throws -> UInt32 {
            guard at + 4 <= bytes.count else { throw fail("unexpected end") }
            var value: UInt32 = 0
            for byte in bytes[at..<at + 4] {
                guard let nibble = Character(Unicode.Scalar(byte)).hexDigitValue, byte < 0x80 else { throw fail("invalid escape") }
                value = value << 4 | UInt32(nibble)
            }
            at += 4
            return value
        }
    }
}

extension JSONValue: Codable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null
        } else if let v = try? c.decode(Bool.self) { self = .bool(v)
        } else if let v = try? c.decode(Double.self) { self = .number(v)
        } else if let v = try? c.decode(String.self) { self = .string(v)
        } else if let v = try? c.decode([JSONValue].self) { self = .array(v)
        } else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    public init(nilLiteral: ()) { self = .null }
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}
