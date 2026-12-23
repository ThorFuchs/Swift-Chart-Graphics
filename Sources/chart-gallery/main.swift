// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsGallery
import SwiftUI

struct GalleryApp: App {
    var body: some Scene {
        WindowGroup("Swift Chart Graphics") {
            #if os(macOS)
            GalleryView().frame(minWidth: 900, minHeight: 600)
            #else
            GalleryView()
            #endif
        }
    }
}

#if os(macOS)
import AppKit

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case nil:
    NSApplication.shared.setActivationPolicy(.regular)
    GalleryApp.main()
case "render" where arguments.count == 2:
    do { try EvidenceRun.render(to: URL(fileURLWithPath: arguments[1], isDirectory: true)) } catch {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(1)
    }
default:
    print("usage: chart-gallery              open the gallery\n       chart-gallery render DIR   draw every profile as PNG and PDF with a report")
    exit(2)
}
#else
GalleryApp.main()
#endif
