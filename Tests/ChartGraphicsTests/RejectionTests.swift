// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import Foundation
import Testing

/// Every contract example, changed in one place at a time. `Fixtures/Rejections.json` lists the reviewed
/// error code of each rejected change. A change that is not listed must be accepted and give a sound plan.
/// Run with `RECORD_REJECTIONS=1` after an intended change of the rules, then review the difference.
enum Mutations {
    static func all(_ request: ChartRequest) -> [(name: String, request: ChartRequest)] {
        guard let rows = request.data.arrayValue, let first = rows.first?.objectValue else { return [] }
        var out: [(String, ChartRequest)] = []
        func data(_ name: String, _ rows: [JSONValue]) {
            var copy = request
            copy.data = .array(rows)
            out.append((name, copy))
        }
        data("no rows", [])
        data("first row repeated", rows + [rows[0]])
        data("rows reversed", rows.reversed())
        if rows.count > 1 {
            data("first row missing", Array(rows.dropFirst()))
            data("first row only", [rows[0]])
        }
        for field in first.keys.sorted() {
            func value(_ name: String, _ new: JSONValue?) {
                var row = first
                row[field] = new
                data("\(field) \(name)", [.object(row)] + rows.dropFirst())
            }
            value("missing", nil)
            switch first[field] {
            case .number(let n):
                value("as text", .string("1"))
                value("negative", .number(-n - 1))
                value("zero", .number(0))
                value("plus one half", .number(n + 0.5))
                value("one million", .number(1e6))
                value("1e308", .number(1e308))
            case .string:
                value("as number", .number(1))
                value("empty", .string(""))
                value("unknown", .string("zz"))
            default: value("null", .null)
            }
        }
        var extra = first
        extra["unexpected"] = .number(1)
        data("extra field", [.object(extra)] + rows.dropFirst())
        for (key, value) in (request.context.objectValue ?? [:]).sorted(by: { $0.key < $1.key }) {
            func context(_ name: String, _ new: JSONValue?) {
                var copy = request
                var members = request.context.objectValue ?? [:]
                members[key] = new
                copy.context = .object(members)
                out.append(("context \(key) \(name)", copy))
            }
            context("missing", nil)
            switch value {
            case .string: context("other text", .string("zz"))
            case .number(let n): context("negative", .number(-n - 1))
            case .array(let list): context("shortened", .array(Array(list.dropFirst())))
            default: break
            }
        }
        var parameters = request
        parameters.parameters = ["unexpected": 1]
        out.append(("extra parameter", parameters))
        return out
    }
}

private let recording = ProcessInfo.processInfo.environment["RECORD_REJECTIONS"] != nil

private func reviewed() throws -> [String: [String: String]] {
    let url = try #require(Bundle.module.url(forResource: "Rejections", withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode([String: [String: String]].self, from: Data(contentsOf: url))
}

@Test func rejections() throws {
    let expected = recording ? [:] : try reviewed()
    var actual: [String: [String: String]] = [:]
    for profile in try ChartProfile.catalog() {
        let all = try Mutations.all(.example(profile.id))
        for (name, request) in all {
            do {
                let plan = try ChartPlan(request)
                #expect(PlanAudit.problems(plan).isEmpty, "\(profile.id): \(name)")
            } catch let issue as ChartIssue {
                actual[profile.id, default: [:]][name] = issue.code.rawValue
                #expect(!issue.message.isEmpty && !issue.path.isEmpty, "\(profile.id): \(name)")
            }
        }
        if recording { continue }
        #expect(actual[profile.id] == expected[profile.id], "\(profile.id)")
        #expect((actual[profile.id]?.count ?? 0) >= 5, "\(profile.id) rejects too little")
    }
    if recording {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/Rejections.json")
        try encoder.encode(actual).write(to: url)
    }
}
