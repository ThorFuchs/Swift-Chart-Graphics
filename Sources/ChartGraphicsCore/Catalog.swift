// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Planning inventory. Only qualified entries may be offered by a production registry.
public struct ChartProfile: Decodable, Identifiable, Sendable, Equatable {
    public enum State: String, Decodable, Sendable { case planned, preview, qualified }
    public let id: String
    public let batch: String
    public let grade: String
    public let overlay: Bool
    public let spec: String
    public let state: State

    public static func catalog() throws -> [ChartProfile] {
        guard let url = Bundle.module.url(forResource: "Profiles", withExtension: "json") else {
            throw ChartIssue(.missingCatalog, "the profile inventory is missing")
        }
        let items = try JSONDecoder().decode([ChartProfile].self, from: Data(contentsOf: url))
        var seen = Set<String>()
        for item in items {
            let parts = item.id.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty }), seen.insert(item.id).inserted else {
                throw ChartIssue(.unknownSelector, "'\(item.id)' is not a unique qualified identity")
            }
        }
        return items
    }
}
