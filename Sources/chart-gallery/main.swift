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
case "examples" where arguments.count == 2:
    do { try ExampleRun.render(to: URL(fileURLWithPath: arguments[1], isDirectory: true)) } catch {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(1)
    }
case "pilot" where arguments.count == 3:
    do { try PilotRun.render(URL(fileURLWithPath: arguments[1], isDirectory: true), to: URL(fileURLWithPath: arguments[2], isDirectory: true)) } catch {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(1)
    }
case "measure" where arguments.count == 2:
    do { try LargeRun.measure(into: URL(fileURLWithPath: arguments[1])) } catch {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(1)
    }
case "measure-one" where arguments.count == 3:
    do { print(String(decoding: try JSONEncoder().encode(LargeRun.one(arguments[1], rows: Int(arguments[2]) ?? 0)), as: UTF8.self)) } catch {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(1)
    }
default:
    print("usage: chart-gallery               open the gallery\n       chart-gallery render DIR    draw every profile as PNG and PDF with a report\n       chart-gallery examples DIR  draw the example of every contract in the rounded look\n       chart-gallery pilot IN OUT  draw the requests of a folder as they are and with the refined finish\n       chart-gallery measure FILE  time and memory of large inputs")
    exit(2)
}
#else
GalleryApp.main()
#endif
