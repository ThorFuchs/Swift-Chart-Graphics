// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import SwiftUI

/// Arrows between two marks, with the change on a badge.
struct ChangeView: View {
    let scene: ChartScene
    let drawings: [ChangeLayout.Drawing]

    var body: some View {
        ForEach(Array(drawings.enumerated()), id: \.offset) { _, drawing in
            let line = Self.path(drawing.line), head = Self.path(drawing.head, closed: true)
            if drawing.change.position == .middle {
                // On a mark the arrow needs an edge, whatever the colour of the mark.
                line.stroke(scene.color(.background), style: StrokeStyle(lineWidth: ChangeLayout.width + 3, lineJoin: .round))
                head.stroke(scene.color(.background), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            }
            ForEach(Array(drawing.guides.enumerated()), id: \.offset) { _, guide in
                Self.path([guide.a, guide.b]).stroke(scene.color(.label), lineWidth: ChangeLayout.width / 2)
            }
            line.stroke(scene.color(.label), style: StrokeStyle(lineWidth: ChangeLayout.width, lineJoin: .round))
            head.fill(scene.color(.label))
        }
        // No line runs over a number.
        ForEach(Array(drawings.enumerated()), id: \.offset) { _, drawing in
            let badge = drawing.badge, frame = CGRect(x: badge.x, y: badge.y, width: badge.width, height: badge.height)
            let pill = Path(roundedRect: frame, cornerRadius: badge.height / 2)
            pill.fill(scene.color(.background))
            pill.stroke(scene.color(.label), lineWidth: 1)
            scene.appearance.text(drawing.change.text, .axisLabel, scene.color(.label)).fixedSize().position(x: frame.midX, y: frame.midY)
        }
    }

    private static func path(_ points: [PlanPoint], closed: Bool = false) -> Path {
        Path { path in
            path.addLines(points.map { CGPoint(x: $0.x, y: $0.y) })
            if closed { path.closeSubpath() }
        }
    }
}
