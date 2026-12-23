// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The offline input contract of one selector, as copied from `Contracts/`.
public struct ChartContract: Decodable, Sendable {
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

    /// Field names in contract order.
    var fields: [String] {
        let item = dataSchema["items"]
        let required = item?["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let all = item?["properties"]?.objectValue?.keys.sorted() ?? []
        return required + all.filter { !required.contains($0) }
    }

    private static let bundled = Result { () throws -> [String: ChartContract] in
        guard let url = Bundle.module.url(forResource: "Contracts", withExtension: "json") else {
            throw ChartIssue(.missingCatalog, "the contract resource is missing")
        }
        return try JSONDecoder().decode([String: ChartContract].self, from: Data(contentsOf: url))
    }

    public static func all() throws -> [String: ChartContract] { try bundled.get() }

    public static func contract(for selector: String) throws -> ChartContract {
        guard let contract = try bundled.get()[selector] else {
            throw ChartIssue(.unknownSelector, "'\(selector)' is not a qualified selector of this package")
        }
        return contract
    }
}

/// Complete input of one chart. The selector is always fully qualified: `model/family/profile`.
public struct ChartRequest: Hashable, Sendable, Codable {
    public var selector: String
    public var data: JSONValue
    public var context: JSONValue
    public var parameters: JSONValue

    public init(selector: String, data: JSONValue, context: JSONValue, parameters: JSONValue = [:]) {
        self.selector = selector
        self.data = data
        self.context = context
        self.parameters = parameters
    }

    /// Bounded decoding of `{"selector", "data", "context", "parameters"}`.
    public init(json: Data, limits: JSONValue.Limits = .init()) throws {
        let value = try JSONValue(parsing: json, limits: limits)
        guard let members = value.objectValue else { throw ChartIssue(.malformed, "a request is a JSON object") }
        let allowed: Set<String> = ["selector", "data", "context", "parameters"]
        if let extra = members.keys.sorted().first(where: { !allowed.contains($0) }) {
            throw ChartIssue(.malformed, "unknown field '\(extra)'", path: "/\(extra)")
        }
        guard let selector = members["selector"]?.stringValue, let data = members["data"], let context = members["context"] else {
            throw ChartIssue(.malformed, "selector, data and context are required")
        }
        self.init(selector: selector, data: data, context: context, parameters: members["parameters"] ?? [:])
    }

    /// The contract's own example.
    public static func example(_ selector: String) throws -> ChartRequest {
        let example = try ChartContract.contract(for: selector).example
        return ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters)
    }
}
