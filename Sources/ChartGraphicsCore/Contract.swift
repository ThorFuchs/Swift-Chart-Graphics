// SPDX-License-Identifier: Apache-2.0
import Foundation
internal import DiagramProfiles
internal import JSON

/// A value that is read once. A failure isn't kept, so the next caller reads again.
///
/// The JSON reader of the catalogue stops in a cancelled task. A `Result` in a static property kept that failure, and no
/// chart was drawn until the app started again.
final class LoadedOnce<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private let load: @Sendable () throws -> Value
    private var value: Value?

    init(_ load: @escaping @Sendable () throws -> Value) { self.load = load }

    func get() throws -> Value {
        try lock.withLock {
            if let value { return value }
            let loaded = try load()
            value = loaded
            return loaded
        }
    }
}

/// The input contract of one selector, from Swift-Diagram-Catalog.
public struct ChartContract: Sendable {
    public struct Example: Decodable, Sendable {
        public let data: JSONValue
        public let context: JSONValue
        public let parameters: JSONValue
    }
    public let purpose: String
    public let origin: String
    public let constraints: [String]
    public let dataSchema: JSONValue
    public let contextSchema: JSONValue
    public let parameterSchema: JSONValue
    public let example: Example

    var schemas: InputSchemas {
        InputSchemas(dataSchema: dataSchema, contextSchema: contextSchema, parameterSchema: parameterSchema)
    }

    private init(_ contract: DiagramContract) throws {
        purpose = contract.semantics.purpose
        origin = contract.origin
        constraints = contract.constraints
        dataSchema = try JSONValue(contract.dataSchema)
        // A contract without a context schema takes no context.
        contextSchema = try contract.contextSchema.map { try JSONValue($0) } ?? ["type": "object", "properties": [:], "additionalProperties": false]
        parameterSchema = try JSONValue(contract.parameterSchema)
        example = Example(data: try JSONValue(contract.example.data),
                          context: try contract.example.context.map { try JSONValue($0) } ?? [:],
                          parameters: try contract.example.parameters.map { try JSONValue($0) } ?? [:])
    }

    private static let source = LoadedOnce { () throws -> DiagramCatalogue in
        do { return try DiagramCatalogue.bundled() } catch {
            throw ChartIssue(.missingCatalog, "the diagram catalogue cannot be read: \(error)")
        }
    }

    /// The contracts of the profiles in this package. The catalogue describes more types.
    private static let bundled = LoadedOnce { () throws -> [String: ChartContract] in
        let catalogue = try source.get()
        var contracts: [String: ChartContract] = [:]
        for profile in try ChartProfile.catalog() {
            guard let type = DiagramType(profile.id), let contract = catalogue.contracts[type] else {
                throw ChartIssue(.missingCatalog, "the diagram catalogue has no contract for '\(profile.id)'")
            }
            contracts[profile.id] = try ChartContract(contract)
        }
        return contracts
    }

    public static func all() throws -> [String: ChartContract] { try bundled.get() }

    /// Where a key of an earlier version of the catalogue leads, and what else changes in the input. Nil for any other key.
    public static func forward(from selector: String) throws -> (selector: String, change: String?)? {
        guard let forward = try DiagramType(selector).flatMap({ try source.get().forwards[$0] }) else { return nil }
        return (forward.to.description, forward.change)
    }

    /// Also takes the keys of earlier versions of the catalogue.
    public static func contract(for selector: String) throws -> ChartContract {
        guard let contract = try bundled.get()[forward(from: selector)?.selector ?? selector] else {
            throw ChartIssue(.unknownSelector, "'\(selector)' is not a qualified selector of this package")
        }
        return contract
    }
}

/// The JSON Schemas of one input format.
struct InputSchemas: Decodable, Sendable {
    let dataSchema: JSONValue
    let contextSchema: JSONValue
    let parameterSchema: JSONValue

    /// Field names in the order of the schema.
    var fields: [String] {
        let item = dataSchema["items"]
        let required = item?["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let all = item?["properties"]?.objectValue?.keys.sorted() ?? []
        return required + all.filter { !required.contains($0) }
    }

    func check(_ request: ChartRequest) throws {
        try SchemaValidator.validate(request.data, dataSchema, path: "/data")
        try SchemaValidator.validate(request.context, contextSchema, path: "/context")
        try SchemaValidator.validate(request.parameters, parameterSchema, path: "/parameters")
    }

    /// How many names of the first row, the context and the parameters this format does not know.
    private func unknownNames(_ request: ChartRequest) -> Int {
        func count(_ value: JSONValue?, _ schema: JSONValue?) -> Int {
            let known = schema?["properties"]?.objectValue ?? [:]
            return (value?.objectValue ?? [:]).keys.count { known[$0] == nil }
        }
        return count(request.data.arrayValue?.first, dataSchema["items"]) + count(request.context, contextSchema)
            + count(request.parameters, parameterSchema)
    }

    // MARK: The format before the catalogue

    /// The formats that this package had before it took its contracts from Swift-Diagram-Catalog, where they differ.
    static let earlier = Result { () throws -> [String: InputSchemas] in
        guard let url = Bundle.module.url(forResource: "EarlierInputs", withExtension: "json") else {
            throw ChartIssue(.missingCatalog, "the earlier input formats are missing")
        }
        return try JSONDecoder().decode([String: InputSchemas].self, from: Data(contentsOf: url))
    }

    /// The format that a request follows: the one of the contract or, where they differ, the earlier one.
    /// A request that follows neither is reported against the format whose names it uses.
    static func matching(_ request: ChartRequest, _ contract: ChartContract) throws -> (schemas: InputSchemas, isEarlier: Bool) {
        let current = contract.schemas
        do {
            try current.check(request)
            return (current, false)
        } catch let issue as ChartIssue {
            guard let former = try earlier.get()[request.selector] else { throw issue }
            do {
                try former.check(request)
                return (former, true)
            } catch let other as ChartIssue {
                throw former.unknownNames(request) < current.unknownNames(request) ? other : issue
            }
        }
    }
}

/// Complete input of one chart. The selector is always fully qualified: `model/family/profile`.
public struct ChartRequest: Hashable, Sendable, Codable {
    public var selector: String
    public var data: JSONValue
    public var context: JSONValue
    public var parameters: JSONValue
    /// Arrows between two marks, as a list of `{"kind": "change", "from", "to", "show", "form", "position"}`.
    /// `from` and `to` name a data point by its own fields, such as `{"category": "2021"}`.
    public var annotations: JSONValue?
    /// A stretch of the value axis to leave out: `{"from": 1000, "to": 47800}`, or `"auto"` for the widest gap between the marks.
    /// Without it the axis is never cut.
    public var valueBreak: JSONValue?
    /// The numbers as a table at the marks: `true`, or `{"total": true, "columns": [{"name", "values"}]}`. A further column has one
    /// value for every row of `data`. Columns and points have the table below, horizontal bars beside them.
    public var dataTable: JSONValue?
    /// The member that stands for several small ones, such as "Other": `{"role": "category", "label": "Other", "entries": [{"name", "value"}]}`.
    /// The caller has added them up; `data` has one member with this label, after all others. It is drawn last and in grey.
    /// `"note": true` writes the entries below the drawing. `{"more": "and {count} more"}` has the words for those without room.
    public var others: JSONValue?
    /// What the pointer shows, as `{"hints": [{"at": {"category": "2025", "segment": "Direct"}, "text": "..."}]}`. `at` names data points by
    /// their own fields; one that fits several gives all of them its text, and of several texts for a point the last one counts.
    /// An empty text shows nothing. A point without one shows its name and value.
    public var interaction: JSONValue?

    public init(selector: String, data: JSONValue, context: JSONValue, parameters: JSONValue = [:], annotations: JSONValue? = nil, valueBreak: JSONValue? = nil, dataTable: JSONValue? = nil,
                others: JSONValue? = nil, interaction: JSONValue? = nil) {
        self.selector = selector
        self.data = data
        self.context = context
        self.parameters = parameters
        self.annotations = annotations
        self.valueBreak = valueBreak
        self.dataTable = dataTable
        self.others = others
        self.interaction = interaction
    }

    /// Bounded decoding of `{"selector", "data", "context", "parameters", "annotations", "valueBreak", "dataTable", "others", "interaction"}`.
    public init(json: Data, limits: JSONValue.Limits = .init()) throws {
        let value = try JSONValue(parsing: json, limits: limits)
        guard let members = value.objectValue else { throw ChartIssue(.malformed, "a request is a JSON object") }
        let allowed: Set<String> = ["selector", "data", "context", "parameters", "annotations", "valueBreak", "dataTable", "others", "interaction"]
        if let extra = members.keys.sorted().first(where: { !allowed.contains($0) }) {
            throw ChartIssue(.malformed, "unknown field '\(extra)'", path: "/\(extra)")
        }
        guard let selector = members["selector"]?.stringValue, let data = members["data"], let context = members["context"] else {
            throw ChartIssue(.malformed, "selector, data and context are required")
        }
        self.init(selector: selector, data: data, context: context, parameters: members["parameters"] ?? [:], annotations: members["annotations"], valueBreak: members["valueBreak"], dataTable: members["dataTable"], others: members["others"], interaction: members["interaction"])
    }

    private static let examples = Result { () throws -> [String: ChartContract.Example] in
        guard let url = Bundle.module.url(forResource: "Examples", withExtension: "json") else {
            throw ChartIssue(.missingCatalog, "the examples are missing")
        }
        return try JSONDecoder().decode([String: ChartContract.Example].self, from: Data(contentsOf: url))
    }

    /// The request that the reviewed pictures and the evidence of this package draw. It stays the same when the
    /// catalogue changes an example. ``ChartContract/example`` is the one of the contract.
    public static func example(_ selector: String) throws -> ChartRequest {
        let selector = try ChartContract.forward(from: selector)?.selector ?? selector
        guard let example = try examples.get()[selector] else {
            throw ChartIssue(.unknownSelector, "'\(selector)' is not a qualified selector of this package")
        }
        return ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters)
    }
}

extension JSONValue {
    /// Numbers become the nearest `Double`, as in ``init(parsing:limits:)``.
    init(_ json: JSON) throws {
        self = switch json {
        case .null: .null
        case .boolean(let flag): .bool(flag)
        case .string(let text): .string(text)
        case .number(let number): .number(try number.doubleValue(policy: .rounded))
        case .array(let items): .array(try items.map { try JSONValue($0) })
        case .object(let object):
            .object(try Dictionary(object.map { ($0.key.string, try JSONValue($0.value)) }) { _, last in last })
        }
    }
}
