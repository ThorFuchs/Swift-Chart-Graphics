// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation

/// Measures plan, picture and PDF of large inputs. Every case has its own process, so its peak memory is its own.
@MainActor
enum LargeRun {
    struct Result: Codable {
        var selector: String
        var rows: Int
        var planMilliseconds: Double?
        var imageMilliseconds: Double?
        var pdfMilliseconds: Double?
        var pdfBytes: Int?
        var peakMemoryMegabytes: Double?
        /// Why there are no numbers.
        var failure: String?
    }

    /// A case that needs longer than this has no usable time.
    private static let patience = 90.0
    private static let sizes = [100, 1_000, 10_000]
    private static let selectors = [
        "multivariate-observations/scatter/xy-scatter", "indexed-series/line/numeric-multiseries-line",
        "keyed-measures/bar/horizontal-ranked-bar", "graphs/network/weighted-adjacency-matrix",
        "fields/field-raster/sampled-field-raster", "fields/vector-field/vector-field",
    ]

    static func measure(into file: URL) throws {
        var results: [Result] = []
        for selector in selectors {
            for rows in sizes {
                let process = Process(), pipe = Pipe()
                process.executableURL = Bundle.main.executableURL
                process.arguments = ["measure-one", selector, "\(rows)"]
                process.standardOutput = pipe
                try process.run()
                let watchdog = DispatchWorkItem { process.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + patience, execute: watchdog)
                let output = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                watchdog.cancel()
                let result = (try? JSONDecoder().decode(Result.self, from: output))
                    ?? Result(selector: selector, rows: rows, failure: process.terminationReason == .uncaughtSignal ? "stopped after \(Int(patience)) seconds or crashed" : "exit code \(process.terminationStatus)")
                results.append(result)
                print("\(selector) \(rows): \(result.failure ?? "plan \(result.planMilliseconds ?? 0) ms, image \(result.imageMilliseconds ?? 0) ms, PDF \(result.pdfMilliseconds ?? 0) ms, \(result.peakMemoryMegabytes ?? 0) MB")")
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(results).write(to: file)
    }

    static func one(_ selector: String, rows: Int) throws -> Result {
        let request = try request(selector, rows), clock = ContinuousClock(), size = CGSize(width: 480, height: 270)
        let appearance = try GalleryStyles.appearance(.standard)
        var result = Result(selector: selector, rows: request.data.arrayValue?.count ?? 0)
        var plan: ChartPlan?
        result.planMilliseconds = rounded(try clock.measure { plan = try ChartPlan(request) })
        guard let plan else { return result }
        let scene = try ChartScene(plan: plan, appearance: appearance)
        result.imageMilliseconds = rounded(try clock.measure { _ = try ChartExport.image(scene, size: size) })
        var pdf = Data()
        result.pdfMilliseconds = rounded(try clock.measure { pdf = try ChartExport.pdf(scene, size: size) })
        result.pdfBytes = pdf.count
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        result.peakMemoryMegabytes = (Double(usage.ru_maxrss) / 1e5).rounded() / 10
        return result
    }

    private static func rounded(_ duration: Duration) -> Double {
        ((Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15) * 10).rounded() / 10
    }

    /// The contract's own example with more rows. The values are made up and the same in every run.
    private static func request(_ selector: String, _ count: Int) throws -> ChartRequest {
        var request = try ChartRequest.example(selector)
        let side = Int(Double(count).squareRoot())
        func wave(_ i: Int) -> Double { (sin(Double(i) * 0.37) * 40 + Double(i * 7919 % 101)).rounded() }
        func grid(_ cell: (Int, Int) -> JSONValue) -> JSONValue { .array((0..<side).flatMap { y in (0..<side).map { cell($0, y) } }) }
        switch selector {
        case "multivariate-observations/scatter/xy-scatter":
            request.data = .array((0..<count).map { ["x": .number(Double($0 * 31 % 997)), "y": .number(wave($0))] })
        case "indexed-series/line/numeric-multiseries-line":
            request.data = .array(["Amber", "Slate"].enumerated().flatMap { s, name in
                (0..<count / 2).map { ["series": .string(name), "x": .number(Double($0)), "y": .number(wave($0 + s * 13))] }
            })
        case "keyed-measures/bar/horizontal-ranked-bar":
            let names = (0..<count).map { "C\($0)" }
            request.data = .array(names.enumerated().map { ["category": .string($1), "value": .number(Double($0 % 97 + 1))] })
            request.context = ["categoryOrder": .array(names.map { .string($0) }), "unit": "count"]
        case "graphs/network/weighted-adjacency-matrix":
            let names = (0..<side).map { "N\($0)" }
            request.data = grid { ["source": .string(names[$1]), "target": .string(names[$0]), "weight": .number(Double(($0 * $1) % 9))] }
            request.context = ["nodeOrder": .string(names.joined(separator: ",")), "selfEdgePolicy": "allowed", "unit": "edge weight"]
        case "fields/field-raster/sampled-field-raster":
            request.data = grid { ["x": .number(Double($0)), "y": .number(Double($1)), "value": .number(wave($0 * $1))] }
        case "fields/vector-field/vector-field":
            request.data = grid { ["x": .number(Double($0)), "y": .number(Double($1)), "u": .number(cos(Double($0))), "v": .number(sin(Double($1) + 0.5))] }
        default: throw ChartIssue(.unsupported, "no large input for '\(selector)'")
        }
        return request
    }
}
#endif
