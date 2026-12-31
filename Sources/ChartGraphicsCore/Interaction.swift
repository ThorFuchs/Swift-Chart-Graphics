// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Reads `interaction` of a request.
enum Hints {
    private static let longest = 1000

    /// The texts for the pointer by the number of the row.
    static func read(_ interaction: JSONValue, _ input: Input) throws -> [Int: String] {
        let root = "/interaction"
        guard let members = interaction.objectValue else { throw ChartIssue(.schema, "expected an object", path: root) }
        if let extra = members.keys.sorted().first(where: { $0 != "hints" }) { throw ChartIssue(.schema, "unknown field '\(extra)'", path: "\(root)/\(extra)") }
        guard let list = members["hints"] else { return [:] }
        guard let hints = list.arrayValue else { throw ChartIssue(.schema, "expected a list", path: "\(root)/hints") }
        guard hints.count <= Input.rowLimit else { throw ChartIssue(.limit, "\(hints.count) texts exceed the limit of \(Input.rowLimit)", path: "\(root)/hints") }
        // Most texts name one point by all of its fields, so one look at each row for a set of fields is enough.
        var rows: [[String]: [[JSONValue]: [Int]]] = [:]
        var out: [Int: String] = [:]
        for (i, hint) in hints.enumerated() {
            let path = "\(root)/hints/\(i)"
            guard let members = hint.objectValue else { throw ChartIssue(.schema, "expected an object", path: path) }
            if let extra = members.keys.sorted().first(where: { !["at", "text"].contains($0) }) { throw ChartIssue(.schema, "unknown field '\(extra)'", path: "\(path)/\(extra)") }
            guard let text = members["text"]?.stringValue else { throw ChartIssue(.schema, "expected a text", path: "\(path)/text") }
            guard text.count <= longest else { throw ChartIssue(.limit, "a text has up to \(longest) characters", path: "\(path)/text") }
            guard let at = members["at"]?.objectValue, !at.isEmpty else { throw ChartIssue(.schema, "expected the values that name a data point", path: "\(path)/at") }
            let fields = at.keys.sorted()
            if let extra = fields.first(where: { !input.fields.contains($0) }) {
                throw ChartIssue(.schema, "'\(extra)' is no field of the data; use \(input.fields.joined(separator: ", "))", path: "\(path)/at/\(extra)")
            }
            if rows[fields] == nil {
                rows[fields] = Dictionary(grouping: input.rows) { row in fields.map { row.values[$0] ?? .null } }.mapValues { $0.map(\.index) }
            }
            guard let found = rows[fields]?[fields.compactMap { at[$0] }] else { throw ChartIssue(.reference, "no data point has these values", path: "\(path)/at") }
            for row in found { out[row] = text }
        }
        return out
    }
}
