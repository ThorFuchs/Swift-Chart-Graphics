// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The JSON Schema 2020-12 keywords the contracts use. An unknown keyword is an error, so a contract
/// cannot gain a rule that nobody checks.
struct SchemaValidator {
    private static let annotations: Set<String> = ["description", "default", "title"]
    private static let known: Set<String> = [
        "type", "properties", "required", "additionalProperties", "items", "enum", "const", "minLength", "maxLength", "pattern",
        "minItems", "maxItems", "uniqueItems", "minimum", "maximum", "exclusiveMinimum", "exclusiveMaximum", "format",
    ]

    /// Keywords anywhere in a schema that `validate` does not know.
    static func unsupported(in schema: JSONValue) -> Set<String> {
        guard let rules = schema.objectValue else { return [] }
        let children = [rules["items"]].compactMap(\.self) + Array((rules["properties"]?.objectValue ?? [:]).values)
        return children.reduce(Set(rules.keys).subtracting(known).subtracting(annotations)) { $0.union(unsupported(in: $1)) }
    }

    static func validate(_ value: JSONValue, _ schema: JSONValue, path: String) throws {
        var validator = SchemaValidator()
        try validator.check(value, schema, path: path, row: nil)
    }

    /// Compiled once per payload, because every row repeats them.
    private var patterns: [String: NSRegularExpression] = [:]

    private mutating func matches(_ text: String, _ pattern: String) throws -> Bool {
        if patterns[pattern] == nil {
            // `$` also accepts a final line break here, which JSON Schema does not.
            let strict = pattern.hasSuffix("$") && !pattern.hasSuffix("\\$") ? pattern.dropLast() + "\\z" : pattern[...]
            patterns[pattern] = try NSRegularExpression(pattern: String(strict))
        }
        return patterns[pattern]?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private mutating func check(_ value: JSONValue, _ schema: JSONValue, path: String, row: Int?) throws {
        guard let rules = schema.objectValue else { throw ChartIssue(.schema, "invalid contract schema", path: path) }
        func fail(_ message: String) -> ChartIssue { ChartIssue(.schema, message, path: path, row: row) }
        if let unknown = rules.keys.first(where: { !Self.known.contains($0) && !Self.annotations.contains($0) }) {
            throw fail("the contract uses the unsupported keyword '\(unknown)'")
        }
        if let type = rules["type"] {
            let names = type.arrayValue?.compactMap(\.stringValue) ?? [type.stringValue ?? ""]
            let actual = value.typeName
            guard names.contains(actual) || (actual == "integer" && names.contains("number")) else {
                throw fail("expected \(names.joined(separator: " or ")), found \(actual)")
            }
        }
        if let options = rules["enum"]?.arrayValue, !options.contains(value) { throw fail("value is not one of the allowed choices") }
        if let constant = rules["const"], constant != value { throw fail("value differs from the required constant") }
        switch value {
        case .number(let n):
            // JSON text cannot express these, a request built in code can.
            guard n.isFinite else { throw fail("the number is not finite") }
            if let limit = rules["minimum"]?.numberValue, n < limit { throw fail("\(n) is below the minimum \(limit)") }
            if let limit = rules["maximum"]?.numberValue, n > limit { throw fail("\(n) is above the maximum \(limit)") }
            if let limit = rules["exclusiveMinimum"]?.numberValue, n <= limit { throw fail("\(n) must be greater than \(limit)") }
            if let limit = rules["exclusiveMaximum"]?.numberValue, n >= limit { throw fail("\(n) must be less than \(limit)") }
        case .string(let s):
            if let limit = rules["minLength"]?.numberValue {
                // A blank label has no identity, so spaces do not count.
                guard Double(s.unicodeScalars.count) >= limit, limit == 0 || s.contains(where: { !$0.isWhitespace })
                else { throw fail("text must not be blank") }
            }
            if let limit = rules["maxLength"]?.numberValue, Double(s.unicodeScalars.count) > limit {
                throw fail("text is longer than \(Int(limit)) characters")
            }
            if let pattern = rules["pattern"]?.stringValue, try !matches(s, pattern) { throw fail("text must match \(pattern)") }
            if let format = rules["format"]?.stringValue {
                guard format == "date" else { throw fail("the contract uses the unsupported format '\(format)'") }
                guard CivilDate(s) != nil else { throw fail("'\(s)' is not an ISO 8601 calendar date") }
            }
        case .array(let items):
            if let limit = rules["minItems"]?.numberValue, Double(items.count) < limit {
                throw fail("\(items.count) items, at least \(Int(limit)) required")
            }
            if let limit = rules["maxItems"]?.numberValue, Double(items.count) > limit {
                throw fail("\(items.count) items, at most \(Int(limit)) allowed")
            }
            if rules["uniqueItems"] == true, Set(items).count != items.count { throw fail("items must be unique") }
            if let schema = rules["items"] {
                for (i, item) in items.enumerated() {
                    try check(item, schema, path: "\(path)/\(i)", row: path == "/data" ? i : row)
                }
            }
        case .object(let members):
            for name in rules["required"]?.arrayValue ?? [] {
                guard let key = name.stringValue, members[key] != nil else {
                    throw ChartIssue(.schema, "missing field '\(name.stringValue ?? "")'", path: path, row: row)
                }
            }
            let properties = rules["properties"]?.objectValue ?? [:]
            for key in members.keys.sorted() {
                guard let member = members[key] else { continue }
                if let schema = properties[key] {
                    try check(member, schema, path: "\(path)/\(key)", row: row)
                } else if rules["additionalProperties"] == false {
                    throw ChartIssue(.schema, "unknown field '\(key)'", path: "\(path)/\(key)", row: row)
                }
            }
        case .null, .bool: break
        }
    }
}
