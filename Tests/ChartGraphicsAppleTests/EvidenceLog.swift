// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import CryptoKit
import Foundation

/// Writes the result of a check for one profile to the file `CHART_EVIDENCE`, one JSON object per line.
/// A test that stops early writes nothing, and `Scripts/build-evidence.py` counts a missing line as a failure.
@MainActor enum EvidenceLog {
    private struct Line: Encodable {
        var target: String, system: String, rendererVersion: String, styleRevision: String
        var check: String, selector: String, context: String?, picture: String?, passed: Bool
        /// Name and digest of the reviewed picture that was compared.
        var file: String?, sha256: String?
    }

    #if os(macOS)
    private static let target = "macOS"
    #else
    private static let target = "iOS simulator"
    #endif

    static func record(_ check: String, _ selector: String, _ context: ChartTheme.Context? = nil, picture: String? = nil, passed: Bool, file: URL? = nil) {
        guard let path = ProcessInfo.processInfo.environment["CHART_EVIDENCE"] else { return }
        let digest = file.flatMap { try? Data(contentsOf: $0) }.map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
        let line = Line(target: target, system: ProcessInfo.processInfo.operatingSystemVersionString, rendererVersion: ChartScene.rendererVersion,
                        styleRevision: ChartTheme.styleRevision, check: check, selector: selector, context: context?.rawValue, picture: picture,
                        passed: passed, file: file?.lastPathComponent, sha256: digest)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard var data = try? encoder.encode(line) else { return }
        data.append(0x0A)
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }
}
