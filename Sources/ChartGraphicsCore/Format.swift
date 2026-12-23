// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Number text is part of the plan, so it never follows the locale of the process.
public struct ChartNumberFormat: Hashable, Sendable, Codable {
    public var decimalSeparator: String
    public var groupingSeparator: String
    public init(decimalSeparator: String = ".", groupingSeparator: String = "") {
        self.decimalSeparator = decimalSeparator
        self.groupingSeparator = groupingSeparator
    }
    public static let posix = ChartNumberFormat()
    public static let german = ChartNumberFormat(decimalSeparator: ",", groupingSeparator: ".")

    /// Every digit that tells the value from its neighbours, for supplied values and axis ticks.
    /// Magnitudes from 10⁹ and below 10⁻⁴ use scientific notation, with the same digits.
    public func exact(_ value: Double) -> String {
        guard value.isFinite else { return String(value) }
        if value == 0 { return "0" }
        let (digits, exponent) = Self.decimal(value)
        let sign = value < 0 ? "-" : ""
        if exponent >= 9 || exponent < -4 {
            return localized(sign + digits.prefix(1) + (digits.count > 1 ? "." + digits.dropFirst() : "")) + "e\(exponent)"
        }
        if exponent < 0 { return localized(sign + "0." + String(repeating: "0", count: -exponent - 1) + digits) }
        let whole = digits.prefix(exponent + 1), rest = digits.dropFirst(exponent + 1)
        return localized(sign + whole + String(repeating: "0", count: exponent + 1 - whole.count) + (rest.isEmpty ? "" : "." + rest))
    }

    /// For values that may be the result of a calculation. A number of at most twelve digits keeps them all.
    /// A longer one, such as a third, is cut to six significant digits, but never above the second decimal place.
    public func string(_ value: Double) -> String {
        guard value.isFinite, value != 0 else { return exact(value) }
        // The sixteenth digit only shows how binary fractions add up: 0.1 + 0.2 is 0.3.
        let clean = Double(String(format: "%.15g", value)) ?? value
        let (digits, exponent) = Self.decimal(clean)
        if digits.count <= 12 { return exact(clean) }
        let kept = exponent >= 9 ? 12 : max(6, exponent + 3)
        return exact(Double(String(format: "%.\(kept - 1)e", value)) ?? value)
    }

    /// The shortest digits that give the same number again, without zeros at the end, and the power of ten of the first one.
    private static func decimal(_ value: Double) -> (digits: String, exponent: Int) {
        let parts = "\(abs(value))".split(separator: "e")
        let number = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        let whole = String(number[0]), all = whole + (number.count > 1 ? String(number[1]) : "")
        let zeros = all.prefix { $0 == "0" }.count
        var digits = String(all.dropFirst(zeros))
        while digits.count > 1, digits.hasSuffix("0") { digits.removeLast() }
        return (digits, whole.count - 1 - zeros + (parts.count > 1 ? Int(parts[1]) ?? 0 : 0))
    }

    public func signed(_ value: Double) -> String { value > 0 ? "+" + string(value) : string(value) }

    private func localized(_ text: String) -> String {
        let negative = text.hasPrefix("-")
        let parts = (negative ? String(text.dropFirst()) : text).split(separator: ".", omittingEmptySubsequences: false)
        var whole = String(parts[0])
        if !groupingSeparator.isEmpty, whole.count > 3 {
            var groups: [String] = []
            while whole.count > 3 { groups.insert(String(whole.suffix(3)), at: 0); whole.removeLast(3) }
            whole = ([whole] + groups).joined(separator: groupingSeparator)
        }
        return (negative ? "\u{2212}" : "") + whole + (parts.count > 1 ? decimalSeparator + parts[1] : "")
    }
}

public struct Tick: Hashable, Sendable, Codable {
    public let value: Double
    public let label: String
    public init(_ value: Double, _ label: String) {
        self.value = value
        self.label = label
    }
}

enum Ticks {
    /// Steps of 1, 2 or 5 times a power of ten. Returns the extended domain and its ticks.
    static func nice(_ low: Double, _ high: Double, count: Int = 5, format: ChartNumberFormat, extend: Bool = true)
        -> (lower: Double, upper: Double, ticks: [Tick]) {
        var (low, high) = (low, high)
        if low == high {
            let pad = low == 0 ? 1 : abs(low) * 0.1
            (low, high) = (low - pad, high + pad)
        }
        // Halving first keeps the span of very large domains finite.
        let raw = (high / 2 - low / 2) / Double(count) * 2
        let power = pow(10, floor(log10(raw)))
        let unit = raw / power
        let step = (unit <= 1 ? 1 : unit <= 2 ? 2 : unit <= 5 ? 5 : 10) * power
        guard step.isFinite, step > 0 else { return (low, high, [Tick(low, format.exact(low)), Tick(high, format.exact(high))]) }
        let slack = 1e-9
        let first = extend ? floor(low / step + slack) : ceil(low / step - slack)
        let last = extend ? ceil(high / step - slack) : floor(high / step + slack)
        guard last - first < 1000, first.isFinite, last.isFinite else {
            return (low, high, [Tick(low, format.exact(low)), Tick(high, format.exact(high))])
        }
        // Round to the step's own precision so 0.1 * 3 is written as 0.3.
        let digits = max(0, -Int(floor(log10(step))))
        let scale = digits <= 15 ? pow(10, Double(digits)) : 1
        let ticks = stride(from: first, through: last, by: 1).map { i -> Tick in
            let v = digits <= 15 ? (i * step * scale).rounded() / scale : Double(String(format: "%.15g", i * step)) ?? i * step
            return Tick(v == 0 ? 0 : v, format.exact(v))
        }
        return (extend ? (ticks.first?.value ?? low) : low, extend ? (ticks.last?.value ?? high) : high, ticks)
    }

    /// Whole-number steps for counts, ranks and positions.
    static func integers(_ low: Int, _ high: Int, limit: Int = 12, format: ChartNumberFormat) -> [Tick] {
        let span = max(1, high - low)
        var step = 1
        for candidate in [1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10_000, 100_000, 1_000_000] {
            step = candidate
            if span / candidate < limit { break }
        }
        return stride(from: low, through: high, by: step).map { Tick(Double($0), format.string(Double($0))) }
    }
}

/// A Gregorian calendar date. Parsing is strict and independent of any time zone.
struct CivilDate: Hashable, Comparable {
    let year: Int, month: Int, day: Int

    init?(_ text: String) {
        let u = Array(text.utf8)
        guard u.count == 10, u[4] == 0x2D, u[7] == 0x2D else { return nil }
        let digits = [0, 1, 2, 3, 5, 6, 8, 9].map { Int(u[$0]) - 48 }
        guard digits.allSatisfy({ (0...9).contains($0) }) else { return nil }
        self.init(digits[0] * 1000 + digits[1] * 100 + digits[2] * 10 + digits[3], digits[4] * 10 + digits[5], digits[6] * 10 + digits[7])
    }

    init?(_ year: Int, _ month: Int, _ day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month) else { return nil }
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let length = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
        guard (1...length).contains(day) else { return nil }
        (self.year, self.month, self.day) = (year, month, day)
    }

    var text: String { String(format: "%04d-%02d-%02d", year, month, day) }
    static func < (a: CivilDate, b: CivilDate) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }
}

/// Civil midnights of one declared zone, measured in elapsed days. A daylight-saving day is 23 or 25 hours long.
struct CivilTime {
    let calendar: Calendar

    init(calendar name: String, timeZone: String) throws {
        guard name.lowercased() == "gregorian" else {
            throw ChartIssue(.unsupported, "calendar '\(name)' is not supported, only gregorian", path: "/context/calendar")
        }
        guard timeZone.lowercased() == "utc" || timeZone.contains("/"), let zone = TimeZone(identifier: timeZone) else {
            throw ChartIssue(.declaration, "'\(timeZone)' is not an IANA time zone", path: "/context/timeZone")
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        self.calendar = calendar
    }

    func days(_ date: CivilDate) throws -> Double {
        guard let instant = calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day)) else {
            throw ChartIssue(.range, "\(date.text) does not exist in the declared zone")
        }
        return instant.timeIntervalSince1970 / 86_400
    }

    /// Ticks on civil boundaries: days, weeks, months, quarters or years.
    func ticks(_ low: CivilDate, _ high: CivilDate, limit: Int = 7) throws -> [Tick] {
        let months = (high.year - low.year) * 12 + high.month - low.month
        let span = try days(high) - days(low)
        var out: [Tick] = []
        if span <= 62 {
            let step = [1, 2, 7, 14].first { span / Double($0) < Double(limit) } ?? 14
            let start = calendar.date(from: DateComponents(year: low.year, month: low.month, day: low.day)) ?? .distantPast
            for i in stride(from: 0, through: 70, by: step) {
                guard let date = calendar.date(byAdding: .day, value: i, to: start) else { continue }
                let part = calendar.dateComponents([.year, .month, .day], from: date)
                guard let civil = CivilDate(part.year ?? 0, part.month ?? 0, part.day ?? 0), civil <= high else { break }
                out.append(Tick(try days(civil), civil.text))
            }
        } else {
            let step = [1, 2, 3, 6, 12, 24, 60, 120, 240, 600, 1200].first { months / $0 < limit } ?? 12_000
            var index = low.year * 12 + low.month - 1
            index = Int((Double(index) / Double(step)).rounded(.up)) * step
            while let civil = CivilDate(index / 12, index % 12 + 1, 1), civil <= high {
                if civil >= low {
                    out.append(Tick(try days(civil), step >= 12 ? String(format: "%04d", civil.year) : String(format: "%04d-%02d", civil.year, civil.month)))
                }
                index += step
            }
        }
        return out
    }
}
