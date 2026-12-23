// SPDX-License-Identifier: Apache-2.0

public enum ChartInputError: Error, Equatable, Sendable {
    case missingCatalog
    case invalidSelector(String)
    case invalidUnit
    case invalidRows
    case duplicateCategory(String)
    case invalidOrder
    case nonFiniteValue(String)
}

/// A measured quantity with a stable category. Validation happens at the plan boundary.
public struct Column: Codable, Equatable, Sendable, Identifiable {
    public let category: String
    public let value: Double
    public var id: String { category }

    public init(category: String, value: Double) {
        self.category = category
        self.value = value
    }
}

/// First prepared input. Ties use the declared category order.
public struct ColumnPlan: Sendable, Equatable {
    public static let selector = "keyed-measures/bar/vertical-category-column"
    public enum Order: String, Codable, Sendable { case input, ascending, descending }
    public let columns: [Column]
    public let unit: String
    public let grid: Bool
    public let showZeroRule: Bool

    public init(data: [Column], unit: String, categoryOrder: [String],
                order: Order = .input, grid: Bool = true, showZeroRule: Bool = true) throws {
        guard unit.contains(where: { !$0.isWhitespace }) else { throw ChartInputError.invalidUnit }
        guard !data.isEmpty, data.count <= 10_000 else { throw ChartInputError.invalidRows }
        guard categoryOrder.count == data.count else { throw ChartInputError.invalidOrder }
        var rows: [String: Column] = [:]
        for row in data {
            guard row.category.contains(where: { !$0.isWhitespace }) else { throw ChartInputError.invalidRows }
            guard row.value.isFinite else { throw ChartInputError.nonFiniteValue(row.category) }
            guard rows.updateValue(row, forKey: row.id) == nil else {
                throw ChartInputError.duplicateCategory(row.id)
            }
        }
        var sorted = try categoryOrder.map { key -> Column in
            guard let item = rows.removeValue(forKey: key) else { throw ChartInputError.invalidOrder }
            return item
        }
        switch order {
        case .input: break
        case .ascending: sorted.sort { $0.value < $1.value }
        case .descending: sorted.sort { $0.value > $1.value }
        }
        self.columns = sorted
        self.unit = unit
        self.grid = grid
        self.showZeroRule = showZeroRule
    }
}
