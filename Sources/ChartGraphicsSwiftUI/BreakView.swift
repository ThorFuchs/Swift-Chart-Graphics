// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import SwiftUI

/// The signs where the value axis leaves out a stretch: on every mark that goes through it, and at the axis.
struct BreakView: View {
    let scene: ChartScene
    let signs: [BreakLayout.Sign]

    var body: some View {
        ForEach(Array(signs.enumerated()), id: \.offset) { _, sign in
            Path { path in
                path.addLines(sign.band.map { CGPoint(x: $0.x, y: $0.y) })
                path.closeSubpath()
            }
            .fill(scene.color(.background))
            Path { path in
                for edge in sign.edges {
                    path.move(to: CGPoint(x: edge.a.x, y: edge.a.y))
                    path.addLine(to: CGPoint(x: edge.b.x, y: edge.b.y))
                }
            }
            .stroke(scene.color(.label), style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
        }
    }
}
