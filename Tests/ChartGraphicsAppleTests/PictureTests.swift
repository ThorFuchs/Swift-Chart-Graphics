// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
@testable import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation
import Testing

private let selector = "multivariate-observations/scatter/image-scatter"

private func request(_ image: String) -> ChartRequest {
    ChartRequest(selector: selector, data: [["x": 1, "y": 1, "asset": "p"]],
                 context: ["xUnit": "a", "yUnit": "b", "pictures": [["picture": "p", "image": .string(image)]]])
}

@MainActor private func picture(_ width: Int, _ height: Int) throws -> String {
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    return try "data:image/png;base64," + ChartExport.png(#require(context.makeImage())).base64EncodedString()
}

/// The request alone is enough to draw it, and it holds the pictures of the catalogue, not placeholders.
@MainActor @Test func picturesOfTheRequestAreDrawn() throws {
    let example = try ChartContract.contract(for: selector).example
    let request = ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters)
    let images = try ChartPictures.images(in: request)
    #expect(Set(images.keys) == (try ChartPlan(request)).assets)
    let scene = try GallerySamples.contractScene(selector, appearance: GalleryStyles.appearance(.standard))
    let pdf = try PDFInspection(ChartExport.pdf(scene, size: CGSize(width: 640, height: 400)))
    #expect(!pdf.rasters.isEmpty)
    #expect(try ChartPictures.images(in: ChartRequest.example(selector)).isEmpty)
}

@MainActor @Test func picturesAreChecked() throws {
    #expect(try ChartPictures.images(in: request(picture(3, 2)))["p"].map { [$0.width, $0.height] } == [3, 2])
    let png = try picture(2, 2)
    for wrong in ["https://example.org/a.png", "data:image/png;base64,AAAA", png.replacingOccurrences(of: "image/png", with: "image/jpeg"), String(png.prefix(60))] {
        #expect(throws: ChartIssue.self, "\(wrong.prefix(40))") { try ChartPictures.images(in: request(wrong)) }
    }
    do {
        _ = try ChartPictures.images(in: request(picture(ChartPictures.largestSide + 1, 1)))
        Issue.record("the picture is too large")
    } catch let issue as ChartIssue { #expect(issue.code == .limit && issue.path == "/context/pictures/0/image") }
}

/// The example of every contract draws in both looks, with every mark on its axis.
@MainActor @Test func examplesOfTheContractsDraw() throws {
    let looks: [(ChartTheme.Context, ChartAppearance)] = [(.standard, try GalleryStyles.appearance(.standard)), (.midnight, try GalleryStyles.appearance(.midnight, profile: .rounded))]
    for profile in try ChartProfile.catalog() {
        for (context, look) in looks {
            do {
                let scene = try GallerySamples.contractScene(profile.id, appearance: look)
                _ = try ChartExport.pdf(scene, size: CGSize(width: 640, height: 400))
                let passed = scene.log.panels.count == scene.plan.panels.count && scene.log.panels.values.allSatisfy { $0.deviation < 0.5 }
                #expect(passed, "\(profile.id)")
                EvidenceLog.record("contract-draws", profile.id, context, passed: passed)
            } catch { Issue.record("\(profile.id): \(error)") }
        }
    }
}
