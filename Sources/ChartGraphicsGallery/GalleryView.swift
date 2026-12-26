// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import DesignTokensCore
import SwiftUI

/// Every profile of the registry with the example of its contract. Works offline on macOS and iOS.
public struct GalleryView: View {
    @State private var profiles: [ChartProfile] = []
    @State private var selected: String?
    @State private var search = ""
    @State private var problem: String?

    public init(selected: String? = nil) { _selected = State(initialValue: selected) }

    private var groups: [(String, [ChartProfile])] {
        let words = search.lowercased().split(separator: " ")
        let shown = profiles.filter { p in words.allSatisfy { p.id.contains($0) } }
        return Dictionary(grouping: shown, by: \.batch).sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    public var body: some View {
        NavigationSplitView {
            List(selection: $selected) {
                ForEach(groups, id: \.0) { batch, members in
                    Section(batch) {
                        ForEach(members, id: \.id) { profile in
                            VStack(alignment: .leading) {
                                Text(verbatim: GalleryText.title(profile.id))
                                Text(verbatim: profile.id.split(separator: "/").dropLast().joined(separator: " / ")).font(.caption).foregroundStyle(.secondary)
                            }
                            .tag(profile.id)
                        }
                    }
                }
            }
            .searchable(text: $search)
            .navigationTitle("Charts")
        } detail: {
            if let problem {
                ContentUnavailableView("The registry is not available", systemImage: "exclamationmark.triangle", description: Text(verbatim: problem))
            } else if let selected {
                GalleryDetail(selector: selected).id(selected)
            } else {
                ContentUnavailableView("Choose a profile", systemImage: "chart.bar.xaxis")
            }
        }
        .task {
            do { profiles = try ChartProfile.catalog() } catch { problem = "\(error)" }
        }
    }
}

enum GalleryText {
    static func title(_ selector: String) -> String {
        let name = (selector.split(separator: "/").last ?? "").replacingOccurrences(of: "-", with: " ")
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}

struct GalleryDetail: View {
    let selector: String
    @State private var look = DiagramProfile.rounded
    @State private var context = ChartTheme.Context.standard
    @State private var showsReviewed = false
    @State private var showsTable = false
    @State private var keys = false
    @State private var selection: ChartItem.ID?
    @State private var viewport = ChartViewport.whole

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Picker("Look", selection: $look) {
                        Text("Rounded").tag(DiagramProfile.rounded)
                        Text("Classic").tag(DiagramProfile.v1)
                    }
                    .pickerStyle(.segmented).frame(maxWidth: 200)
                    Picker("Style", selection: $context) {
                        ForEach(ChartTheme.Context.allCases, id: \.self) { Text(verbatim: $0.rawValue.capitalized).tag($0) }
                    }
                    .pickerStyle(.segmented).frame(maxWidth: 320)
                    Toggle("Test data", isOn: $showsReviewed)
                    Toggle("Table", isOn: $showsTable)
                    Toggle("Keys", isOn: $keys)
                    Button("Show all") { viewport = .whole }.disabled(viewport.isWhole)
                }
                switch content {
                case .success(let scene): chart(scene)
                case .failure(let error): Label { Text(verbatim: "\(error)") } icon: { Image(systemName: "exclamationmark.triangle") }
                }
            }
            .padding()
        }
        .navigationTitle(Text(verbatim: GalleryText.title(selector)))
        // The other example has other items.
        .onChange(of: showsReviewed) { (selection, viewport) = (nil, .whole) }
    }

    private var content: Result<ChartScene, any Error> {
        Result {
            let appearance = try GalleryStyles.appearance(context, profile: look)
            let options = ChartOptions(redundancyKeys: keys ? true : nil)
            return showsReviewed ? try GallerySamples.scene(selector, appearance: appearance, options: options)
                : try GallerySamples.contractScene(selector, appearance: appearance, options: options)
        }
    }

    @ViewBuilder private func chart(_ scene: ChartScene) -> some View {
        if showsTable {
            ChartTableView(scene.plan).frame(minHeight: 320)
        } else {
            ChartView(scene, selection: $selection, viewport: $viewport)
                .frame(maxWidth: 960).aspectRatio(16 / 9, contentMode: .fit)
            let item = scene.plan.items.first { $0.id == selection }
            Text(verbatim: item.map { "\($0.label): \($0.value)" } ?? "Nothing selected").font(.callout).foregroundStyle(item == nil ? .secondary : .primary)
        }
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: selector).font(.caption.monospaced()).textSelection(.enabled)
            Text(verbatim: scene.plan.summary).font(.callout)
            ForEach(Array(scene.plan.diagnostics.enumerated()), id: \.offset) { _, d in
                Text(verbatim: "\(d.kind.rawValue): \(d.message)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Styles are resolved once per profile and context.
@MainActor
public enum GalleryStyles {
    private static var cache: [String: ChartAppearance] = [:]
    public static func appearance(_ context: ChartTheme.Context, profile: DiagramProfile = .v1, scales: ChartScaleProfile? = nil) throws -> ChartAppearance {
        let scales = scales ?? (profile == .rounded ? .rounded : .v1)
        let key = "\(profile.rawValue) \(context.rawValue) \(scales.rawValue)"
        if let known = cache[key] { return known }
        let fresh = try ChartAppearance(theme: ChartTheme(profile: profile, context: context, scales: scales))
        cache[key] = fresh
        return fresh
    }
}
