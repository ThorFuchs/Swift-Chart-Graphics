// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import SwiftUI

/// The numbers below or beside a plot, in the coordinates of the plot. It draws beyond the plot, in the room that its panel keeps free.
struct DataTableView: View {
    let scene: ChartScene
    let drawing: TableLayout.Drawing
    let legend: [LegendEntry]
    let keys: Bool

    var body: some View {
        ForEach(Array(drawing.swatches.enumerated()), id: \.offset) { _, swatch in
            LegendSwatch(scene: scene, entry: legend[swatch.legend], keys: keys).position(x: swatch.center.x, y: swatch.center.y)
        }
        ForEach(Array(drawing.texts.enumerated()), id: \.offset) { _, text in
            scene.appearance.text(text.text, text.role, scene.color(text.color), scale: text.scale)
                .multilineTextAlignment(text.alignment == .leading ? .leading : text.alignment == .center ? .center : .trailing)
                .fixedSize()
                .position(x: text.frame.x + text.frame.width / 2, y: text.frame.y + text.frame.height / 2)
        }
    }

    /// Lines lie behind the marks and the arrows.
    static func rules(_ drawing: TableLayout.Drawing, _ scene: ChartScene) -> some View {
        ForEach([false, true], id: \.self) { strong in
            Path { path in
                for rule in drawing.rules where rule.isStrong == strong {
                    path.move(to: CGPoint(x: rule.from.x, y: rule.from.y))
                    path.addLine(to: CGPoint(x: rule.to.x, y: rule.to.y))
                }
            }
            .stroke(scene.color(strong ? .muted : .stroke), style: scene.style(.hairline))
        }
    }
}
