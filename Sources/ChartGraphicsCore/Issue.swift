// SPDX-License-Identifier: Apache-2.0

/// One rejected request. The location names the original input, not the prepared plan.
public struct ChartIssue: Error, Hashable, Sendable, Codable, CustomStringConvertible {
    public enum Code: String, Codable, Sendable, CaseIterable {
        case malformed, limit, unknownSelector, missingCatalog
        /// The payload does not match the contract's JSON Schema.
        case schema
        case duplicate, order, incomplete, membership, range, sum, geometry, reference, declaration
        case unsupported
    }

    public let code: Code
    /// JSON pointer such as `/data/3/value`.
    public let path: String
    /// Zero-based index of the input row.
    public let row: Int?
    /// The row's identity as written by the caller, for example its category.
    public let identity: String?
    public let message: String

    public init(_ code: Code, _ message: String, path: String = "", row: Int? = nil, identity: String? = nil) {
        self.code = code
        self.message = message
        self.path = path
        self.row = row
        self.identity = identity
    }

    public var description: String {
        let place = path.isEmpty ? "" : " at \(path)"
        let who = identity.map { " (\($0))" } ?? ""
        return "\(code.rawValue)\(place)\(who): \(message)"
    }
}

/// Something the reader should know about an accepted request. Never a silent repair.
public struct ChartDiagnostic: Hashable, Sendable, Codable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        /// Supplied nowhere and drawn as a gap or a "no data" cell, never as zero.
        case missing
        /// Supplied, but without a visible mark (zero area, zero length).
        case invisible
        /// Marks share a position.
        case coincident
        /// A comparison that the data only partly supports.
        case comparability
        /// A rule the package chose because the contract leaves it open.
        case convention
    }
    public let kind: Kind
    public let message: String
}
