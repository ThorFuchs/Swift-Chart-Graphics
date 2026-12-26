// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import SwiftUI

/// Lines at a mean or a target, with their names.
struct ValueLineView: View {
    let scene: ChartScene
    let drawings: [ValueLineLayout.Drawing]

    var body: some View {
        ForEach(Array(drawings.enumerated()), id: \.offset) { _, drawing in
            Path { path in
                for piece in drawing.pieces {
                    path.move(to: CGPoint(x: piece.a.x, y: piece.a.y))
                    path.addLine(to: CGPoint(x: piece.b.x, y: piece.b.y))
                }
            }
            .stroke(scene.color(.label), style: StrokeStyle(lineWidth: ValueLineLayout.width, dash: ValueLineLayout.dash.map { CGFloat($0) }))
        }
        // The names stand on the background, because a mark may lie under them.
        ForEach(Array(drawings.enumerated()), id: \.offset) { _, drawing in
            let label = drawing.label
            RoundedRectangle(cornerRadius: 3).fill(scene.color(.background))
                .frame(width: label.width + 4, height: label.height)
                .position(x: label.x + label.width / 2, y: label.y + label.height / 2)
            scene.appearance.text(drawing.line.text, .axisLabel, scene.color(.label)).fixedSize()
                .position(x: label.x + label.width / 2, y: label.y + label.height / 2)
        }
    }
}
