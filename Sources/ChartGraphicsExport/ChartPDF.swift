// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation
import SwiftUI

public enum ChartPDFError: Error { case invalidFrame, missingContext, noPage }

/// The caller supplies physical points. No implicit interpretation of source pixels.
@MainActor
public enum ChartPDF {
    public static func render(_ chart: CategoryColumns, size: CGSize) throws -> Data {
        guard size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0, size.width <= 8192, size.height <= 8192 else {
            throw ChartPDFError.invalidFrame
        }
        let bytes = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: bytes as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw ChartPDFError.missingContext
        }
        let renderer = ImageRenderer(content: chart.frame(width: size.width, height: size.height))
        var drewPage = false
        renderer.render { _, draw in
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            drewPage = true
        }
        context.closePDF()
        guard drewPage, bytes.length > 0 else { throw ChartPDFError.noPage }
        return bytes as Data
    }
}
