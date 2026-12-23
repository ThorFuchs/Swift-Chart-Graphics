// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import SwiftUI

/// Vector geometry in the plot's coordinates.
struct OverlayLayer: View {
    let scene: ChartScene
    let layer: Layer
    let transform: PlotTransform

    var body: some View {
        switch layer {
        case .shapes(let shapes):
            ForEach(Array(shapes.enumerated()), id: \.offset) { _, shape in
                let path = path(shape.steps)
                if let fill = shape.fill { path.fill(scene.color(fill)) }
                if let line = shape.line {
                    let style = scene.style(shape.stroke)
                    // SwiftUI starts the dashes of a closed rectangle at another corner in a picture than in a PDF, so they are cut here.
                    let dashes = style.dash.isEmpty ? path : Path(path.cgPath.copy(dashingWithPhase: 0, lengths: style.dash))
                    dashes.stroke(scene.color(line), style: StrokeStyle(lineWidth: style.lineWidth, lineCap: style.lineCap, lineJoin: style.lineJoin))
                }
            }
        case .arrows(let arrows):
            ForEach(Array(arrows.enumerated()), id: \.offset) { _, arrow in self.arrow(arrow) }
        case .images(let images):
            ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                if let asset = scene.assets[image.asset], let p = transform.point(PlanPoint(image.x, image.y)) {
                    Image(decorative: asset, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .frame(width: image.size, height: image.size).position(x: p.x, y: p.y)
                }
            }
        default: EmptyView()
        }
    }

    private func place(_ p: PlanPoint) -> CGPoint {
        transform.point(p).map { CGPoint(x: $0.x, y: $0.y) } ?? .zero
    }

    private func path(_ steps: [PathStep]) -> Path {
        Path { path in
            for step in steps {
                switch step {
                case .move(let p): path.move(to: place(p))
                case .line(let p): path.addLine(to: place(p))
                case .curve(let p, let a, let b): path.addCurve(to: place(p), control1: place(a), control2: place(b))
                case .close: path.closeSubpath()
                }
            }
        }
    }

    @ViewBuilder private func arrow(_ arrow: Layer.Arrow) -> some View {
        if let a = transform.point(arrow.fromX, arrow.fromY), let b = transform.point(arrow.toX, arrow.toY),
           let geometry = ArrowGeometry(from: a, to: b, head: arrow.head, trim: arrow.trim) {
            let color = scene.color(arrow.paint)
            Path { $0.move(to: CGPoint(geometry.start)); $0.addLine(to: CGPoint(geometry.neck)) }.stroke(color, style: scene.style(.theme))
            Path { path in
                path.addLines([geometry.tip, geometry.left, geometry.right].map { CGPoint($0) })
                path.closeSubpath()
            }.fill(color)
        }
    }
}

extension CGPoint {
    init(_ p: PlanPoint) { self.init(x: p.x, y: p.y) }
}

/// Redundant marks for filled areas, shown when colour must not carry a series alone.
struct KeyLetters: View {
    let scene: ChartScene
    let panel: Panel
    let transform: PlotTransform

    /// Direct labels that are already drawn. A key moves aside for them.
    let taken: [PlanRect]

    var body: some View {
        ForEach(Array(places.enumerated()), id: \.offset) { _, place in
            scene.appearance.text(place.key, .legendLabel, scene.color(.label))
                .padding(.horizontal, 1)
                .background(scene.color(.background).opacity(0.8))
                .fixedSize()
                .position(x: place.center.x, y: place.center.y)
        }
    }

    private var places: [(key: String, center: PlanPoint)] {
        let face = scene.appearance.face(.legendLabel)
        return KeyPlacement.places(panel, transform) { face.size($0) }.map { place in
            let size = face.size(place.key), width = size.width + 2
            let own = PlanRect(x: place.center.x - width / 2, y: place.center.y - size.height / 2, width: width, height: size.height)
            guard let label = taken.first(where: { $0.intersects(own) }) else { return place }
            // Beside the label the key stays inside flat bars too.
            return (place.key, PlanPoint(label.x - width / 2 - 3, label.y + label.height / 2))
        }
    }
}
