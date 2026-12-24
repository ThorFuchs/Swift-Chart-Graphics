// Prints what Apple's own `.gradient` does to a colour, from top to bottom.
import SwiftUI
import AppKit
@MainActor func run() {
    for (name, color) in [("blue", Color.blue), ("green", .green), ("orange", .orange)] {
        let r = ImageRenderer(content: Rectangle().fill(color.gradient).frame(width: 20, height: 100))
        guard let image = r.cgImage else { continue }
        let rep = NSBitmapImageRep(cgImage: image)
        print(name, [0, 25, 50, 75, 99].map { y -> String in
            let c = rep.colorAt(x: 10, y: y)!.usingColorSpace(.sRGB)!
            return String(format: "%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
        })
    }
}
MainActor.assumeIsolated { run() }
