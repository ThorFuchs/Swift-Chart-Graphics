// The same tree in today's style and with other values in the public GraphStyle.
import CoreGraphics
import Foundation
import GraphGraphicsCore
import GraphGraphicsPDF
import ImageIO
import UniformTypeIdentifiers

let out = URL(fileURLWithPath: CommandLine.arguments[1])
var apple = GraphStyle(ink: .init(hex: 0x1C1C1E), paper: .init(hex: 0xFFFFFF), rule: .init(hex: 0xC7C7CC), accent: .init(hex: 0x007AFF))
apple.nodeStroke = apple.nodeStroke.opacity(0)
apple.nodeFill = .init(hex: 0xE5F1FF)
apple.cornerRadius = 11
apple.lineWidth = 1.5
var today = GraphStyle.light
today.background = .init(hex: 0xFFFFFF)
let names: [(String, String?)] = [("Diagram Engine", nil), ("Charts", "Diagram Engine"), ("Bars", "Charts"), ("Lines", "Charts"), ("Graphs", "Diagram Engine"), ("Trees", "Graphs"), ("Networks", "Graphs")]
for (file, style) in [("graph-today", today), ("graph-apple", apple)] {
    let text = GraphText(font: style.font)
    let scene = try TidyTreeLayout().layout(names.map { TreeItem(try text.node(id: .init($0.0), label: $0.0), parent: $0.1.map { NodeID($0) }) })
    let image = try GraphRenderer(scene, style: style).image(scale: 3)
    let target = CGImageDestinationCreateWithURL(out.appendingPathComponent(file + ".png") as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(target, image, nil)
    precondition(CGImageDestinationFinalize(target))
}
