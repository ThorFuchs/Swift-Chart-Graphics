// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import Foundation
import Testing

/// Writes the plan of every contract example to the folder `DUMP_PLANS`, as `chart-gallery render` does on macOS. Without the variable nothing is written.
@Test func plansSurviveTheirFileForm() throws {
    let target = ProcessInfo.processInfo.environment["DUMP_PLANS"].map { URL(fileURLWithPath: $0) }
    for profile in try ChartProfile.catalog() {
        let plan = try ChartPlan(.example(profile.id)), data = Data(try plan.debugJSON().utf8)
        #expect(try JSONDecoder().decode(ChartPlan.self, from: data) == plan)
        guard let folder = target?.appending(path: profile.id) else { continue }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appending(path: "plan.json"))
    }
}
