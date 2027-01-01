// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import Foundation
import Testing

private func plan(_ interaction: JSONValue, selector: String = "keyed-measures/bar/grouped-column") throws -> ChartPlan {
    var request = try ChartRequest.example(selector)
    request.interaction = interaction
    return try ChartPlan(request)
}

@Test func hintsAreReadFromJSON() throws {
    let example = try ChartRequest.example("keyed-measures/bar/grouped-column")
    var members = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(example)) as? [String: Any])
    members["interaction"] = ["hints": [["at": ["category": "North"], "text": "Up"]]]
    let read = try ChartPlan(ChartRequest(json: JSONSerialization.data(withJSONObject: members)))
    #expect(read.items.count { $0.hint == "Up" } == 2 && read.items.count { $0.hint == nil } == 2)
    // Nothing else changes, and a plan without texts is the same as before.
    #expect(try read.panels == ChartPlan(example).panels && !ChartPlan(example).debugJSON().contains("hint"))
}

@Test func wrongHintsAreRefused() throws {
    func issue(_ interaction: JSONValue) -> String {
        do { _ = try plan(interaction); return "accepted" } catch let issue as ChartIssue { return issue.path ?? "" } catch { return "\(error)" }
    }
    let good: JSONValue = ["category": "North"]
    #expect(issue(["hints": [["at": good, "text": "x"]]]) == "accepted" && issue([:]) == "accepted")
    #expect(issue([]) == "/interaction" && issue(["hover": true]) == "/interaction/hover" && issue(["hints": "x"]) == "/interaction/hints")
    #expect(issue(["hints": [["at": good]]]) == "/interaction/hints/0/text" && issue(["hints": [["text": "x"]]]) == "/interaction/hints/0/at")
    #expect(issue(["hints": [["at": ["place": "North"], "text": "x"]]]) == "/interaction/hints/0/at/place")
    #expect(issue(["hints": [["at": ["category": "East"], "text": "x"]]]) == "/interaction/hints/0/at")
    #expect(issue(["hints": [["at": good, "text": .string(String(repeating: "x", count: 1001))]]]) == "/interaction/hints/0/text")
}
