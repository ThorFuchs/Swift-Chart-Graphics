import Charts
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

let top = Color(.sRGB, red: 0.5, green: 0.76, blue: 1), bottom = Color(.sRGB, red: 0, green: 0.53, blue: 1)
func gradient(_ opacity: Double) -> LinearGradient {
    LinearGradient(colors: [top.opacity(opacity), bottom.opacity(opacity)], startPoint: .top, endPoint: .bottom)
}

struct Probe: View {
    let way: String
    @ChartContentBuilder func paint(_ content: some ChartContent) -> some ChartContent {
        switch way {
        case "colours": content.foregroundStyle(gradient(0.3))
        case "mark": content.foregroundStyle(gradient(1)).opacity(0.3)
        case "style": content.foregroundStyle(gradient(1).opacity(0.3))
        case "any-style": content.foregroundStyle(AnyShapeStyle(AnyShapeStyle(gradient(1)).opacity(0.3)))
        case "flat": content.foregroundStyle(bottom.opacity(0.3))
        default: content.foregroundStyle(gradient(1))
        }
    }
    @ViewBuilder var shape: some View {
        let circle = Circle()
        switch way {
        case "colours": circle.fill(gradient(0.3))
        case "mark": circle.fill(gradient(1)).opacity(0.3)
        case "style": circle.fill(gradient(1).opacity(0.3))
        case "any-style": circle.fill(AnyShapeStyle(AnyShapeStyle(gradient(1)).opacity(0.3)))
        case "flat": circle.fill(bottom.opacity(0.3))
        default: circle.fill(gradient(1))
        }
    }
    var body: some View {
        HStack {
            Chart {
                RuleMark(y: .value("y", 3)).foregroundStyle(.black)
                paint(ForEach(0..<5, id: \.self) { AreaMark(x: .value("x", $0), yStart: .value("a", 0), yEnd: .value("b", [2, 5, 4, 6, 3][$0]), series: .value("s", "a")) })
                paint(ForEach(0..<5, id: \.self) { AreaMark(x: .value("x", $0), yStart: .value("a", 0), yEnd: .value("b", [5, 2, 3, 4, 6][$0]), series: .value("s", "b")) })
            }.chartLegend(.hidden)
            Chart {
                RuleMark(y: .value("y", 3)).foregroundStyle(.black)
                paint(BarMark(x: .value("x", "A"), yStart: .value("a", 0), yEnd: .value("b", 5)))
                paint(BarMark(x: .value("x", "A"), yStart: .value("a", 0), yEnd: .value("b", 4), width: .ratio(0.3)))
            }.chartLegend(.hidden)
            ZStack { Rectangle().fill(.black).frame(height: 2); shape }
        }.padding().frame(width: 640, height: 220).background(.white)
    }
}

@main struct Main {
    @MainActor static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        for way in ["colours", "mark", "style", "any-style", "flat", "opaque"] {
            let renderer = ImageRenderer(content: Probe(way: way))
            renderer.isOpaque = true
            let target = CGImageDestinationCreateWithURL(folder.appending(path: way + ".png") as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(target, renderer.cgImage!, nil)
            CGImageDestinationFinalize(target)
            var box = CGRect(x: 0, y: 0, width: 640, height: 220)
            let file = folder.appending(path: way + ".pdf")
            let context = CGContext(file as CFURL, mediaBox: &box, nil)!
            renderer.render { _, draw in context.beginPDFPage(nil); draw(context); context.endPDFPage() }
            context.closePDF()
            // The same page as Core Graphics draws it.
            let page = CGPDFDocument(file as CFURL)!.page(at: 1)!
            let bitmap = CGContext(data: nil, width: 640, height: 220, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            bitmap.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); bitmap.fill(box); bitmap.drawPDFPage(page)
            let again = CGImageDestinationCreateWithURL(folder.appending(path: way + ".page.png") as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(again, bitmap.makeImage()!, nil)
            CGImageDestinationFinalize(again)
        }
    }
}
