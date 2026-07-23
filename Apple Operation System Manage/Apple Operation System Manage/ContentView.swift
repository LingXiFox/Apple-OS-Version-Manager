//
//  ContentView.swift
//  Apple Operation System Manage
//
//  Full-bleed canvas + floating glass sidebar.
//

import SwiftData
import SwiftUI

private enum CatalogViewMode: String, CaseIterable, Identifiable {
    case roadmap
    case list
    var id: String { rawValue }
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme

    @State private var selection: String?
    @State private var searchText = ""
    @State private var roadmapOS = "iOS"
    @State private var selectedSeriesKey: String?
    @State private var selectedPlatforms: Set<String> = ["iOS", "iPadOS", "macOS"]
    @State private var selectedChannels: Set<String> = Set(ReleaseChannel.browseable.map(\.rawValue))
    @State private var viewMode: CatalogViewMode = .roadmap
    @State private var showSDKSimulator = false
    @State private var sidebarCollapsed = false

    @State private var isRefreshing = false
    @State private var progress = IngestProgress.idle
    @State private var bannerMessage: String?
    @State private var bannerIsError = false

    /// Cache graphs only; layout is viewport-dependent and done inside SeriesRoadmapView.
    @State private var graphCache: [String: RoadmapSeriesGraph] = [:]
    @State private var seriesListCache: [RoadmapSeriesInfo] = []

    @Query(sort: [SortDescriptor(\FirmwareRelease.releasedAt, order: .reverse)])
    private var allReleases: [FirmwareRelease]

    @Query private var snapshots: [IngestSnapshot]

    private var buildOptions: RoadmapBuildOptions {
        RoadmapBuildOptions(
            includeSDKSimulator: showSDKSimulator,
            materializePublicLane: true
        )
    }

    private var selectedRelease: FirmwareRelease? {
        guard let selection else { return nil }
        return allReleases.first(where: { $0.id == selection })
    }

    private var activeSeriesKey: String? {
        if let selectedSeriesKey,
           seriesListCache.contains(where: { $0.key == selectedSeriesKey }) {
            return selectedSeriesKey
        }
        return seriesListCache.first?.key
    }

    private var activeGraph: RoadmapSeriesGraph? {
        guard let key = activeSeriesKey else { return nil }
        if let cached = graphCache[key] { return cached }
        return buildGraph(for: key)
    }

    private let platformChoices = [
        "iOS", "iPadOS", "macOS", "watchOS", "tvOS", "visionOS", "AirPods", "audioOS",
    ]

    private var currentCount: Int {
        allReleases.reduce(0) { $0 + ($1.isCurrent ? 1 : 0) }
    }

    private var seriesTitle: String {
        guard let key = activeSeriesKey,
              let info = seriesListCache.first(where: { $0.key == key }) else {
            return "版本路线图"
        }
        return info.title
    }

    var body: some View {
        ZStack {
            stageLayer
            sidebarLayer
            detailLayer
            collapseButtonLayer
            toastLayer
        }
        .onAppear {
            rebuildAllCaches()
            Task { await fetchPublicBetaRSS() }
        }
        .onChange(of: allReleases.count) { _, _ in rebuildAllCaches() }
        .onChange(of: roadmapOS) { _, _ in
            selectedSeriesKey = nil
            selection = nil
            rebuildAllCaches()
        }
        .onChange(of: showSDKSimulator) { _, _ in rebuildAllCaches() }
    }

    // MARK: - Layers

    @ViewBuilder
    private var stageLayer: some View {
        if viewMode == .roadmap {
            SeriesRoadmapView(
                graph: activeGraph,
                selection: $selection,
                seriesKey: activeSeriesKey
            )
            .ignoresSafeArea()
        } else {
            listStage
                .ignoresSafeArea()
        }
    }

    private var listStage: some View {
        ZStack {
            stageBackground
            InfiniteGridBackground(offset: .zero, zoom: 1, colorScheme: colorScheme)
            ReleaseListView(
                selection: $selection,
                platforms: selectedPlatforms,
                channels: selectedChannels,
                searchText: searchText
            )
            .scrollContentBackground(.hidden)
            .padding(.leading, sidebarCollapsed ? 28 : GlassChrome.sidebarWidth + 32)
            .padding([.trailing, .vertical], 16)
            .searchable(text: $searchText, prompt: "版本号 / Build")
        }
    }

    private var stageBackground: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color(red: 0.07, green: 0.08, blue: 0.11), Color(red: 0.03, green: 0.04, blue: 0.06)]
                : [Color(red: 0.94, green: 0.95, blue: 0.97), Color(red: 0.88, green: 0.90, blue: 0.93)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    @ViewBuilder
    private var sidebarLayer: some View {
        if !sidebarCollapsed {
            HStack {
                floatingSidebar
                    .padding(.leading, GlassChrome.panelPadding)
                    .padding(.vertical, GlassChrome.panelPadding)
                Spacer(minLength: 0)
            }
            .transition(.move(edge: .leading).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var detailLayer: some View {
        if viewMode == .roadmap, let release = selectedRelease {
            HStack {
                Spacer()
                FloatingDetailPanel(release: release) {
                    selection = nil
                }
                .padding(GlassChrome.panelPadding)
            }
            .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var collapseButtonLayer: some View {
        if sidebarCollapsed {
            VStack {
                Button {
                    sidebarCollapsed = false
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.title3)
                        .padding(12)
                        .background { GlassChrome.panelBackground(cornerRadius: 14) }
                }
                .buttonStyle(.plain)
                .padding(GlassChrome.panelPadding)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var toastLayer: some View {
        VStack {
            Spacer()
            if isRefreshing {
                refreshBanner
            } else if let bannerMessage {
                Text(bannerMessage)
                    .font(.subheadline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background { GlassChrome.panelBackground(cornerRadius: 12) }
                    .onTapGesture { self.bannerMessage = nil }
            }
        }
        .padding(20)
    }

    // MARK: - Sidebar content

    private var floatingSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(seriesTitle)
                        .font(.headline)
                    Text("Apple OS · 信息展示")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    sidebarCollapsed = true
                } label: {
                    Image(systemName: "sidebar.leading")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(16)

            Picker("模式", selection: $viewMode) {
                Text("路线图").tag(CatalogViewMode.roadmap)
                Text("列表").tag(CatalogViewMode.list)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.bottom, 12)

            Divider().opacity(0.3)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if viewMode == .roadmap {
                        Text("平台")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        // Multi-row chips — iOS / iPad / Mac / Watch / TV / Vision / AirPods
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 72), spacing: 6)],
                            spacing: 6
                        ) {
                            ForEach(platformChoices, id: \.self) { key in
                                let on = roadmapOS == key
                                Button {
                                    roadmapOS = key
                                } label: {
                                    Text(platformLabel(key))
                                        .font(.caption2.weight(on ? .semibold : .regular))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(on ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06))
                                        )
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(
                                                    on ? Color.accentColor.opacity(0.6) : Color.clear,
                                                    lineWidth: 1
                                                )
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Text("系列（一张图）")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)

                        if seriesListCache.isEmpty {
                            Text(allReleases.isEmpty ? "请先刷新目录" : "无系列")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(seriesListCache) { series in
                                seriesRow(series)
                            }
                        }

                        Toggle("显示 SDK / 模拟器", isOn: $showSDKSimulator)
                            .controlSize(.small)
                            .padding(.top, 8)

                        Text(publicBetaStatusLine)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("平台筛选")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(["iOS", "iPadOS", "macOS"], id: \.self) { key in
                            Toggle(key, isOn: bindingPlatform(key))
                                .toggleStyle(.checkbox)
                        }
                    }

                    Divider().opacity(0.25)

                    LabeledContent("本地") {
                        Text("\(allReleases.count)").monospacedDigit()
                    }
                    LabeledContent("当前可用") {
                        Text("\(currentCount)").monospacedDigit()
                    }
                    if let snap = snapshots.first, let msg = snap.lastMessage {
                        Text(msg)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
            }

            Divider().opacity(0.3)

            Button {
                Task { await refreshCatalog() }
            } label: {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                } else {
                    Label("刷新目录", systemImage: "arrow.triangle.2.circlepath")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isRefreshing)
            .padding(14)
        }
        .frame(width: GlassChrome.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background { GlassChrome.chromeBackground() }
    }

    private func seriesRow(_ series: RoadmapSeriesInfo) -> some View {
        let active = series.key == activeSeriesKey
        return Button {
            selectSeries(series.key)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(series.title)
                        .font(.body.weight(active ? .semibold : .regular))
                        .foregroundStyle(.primary)
                    Text("\(series.nodeCount) 节点")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if active {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(active ? Color.accentColor.opacity(0.16) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func bindingPlatform(_ key: String) -> Binding<Bool> {
        Binding(
            get: { selectedPlatforms.contains(key) },
            set: { on in
                if on { selectedPlatforms.insert(key) }
                else { selectedPlatforms.remove(key) }
            }
        )
    }

    // MARK: - Cache / data

    private var publicBetaStatusLine: String {
        let n = PublicBetaIndex.shared.keys.count
        let sources = PublicBetaIndex.shared.lastSources
        if sources.isEmpty {
            return "公测索引 \(n)（seed）"
        }
        return "公测索引 \(n) · \(sources.joined(separator: "+"))"
    }

    private func platformLabel(_ key: String) -> String {
        switch key {
        case "visionOS": return "Vision"
        case "watchOS": return "Watch"
        case "tvOS": return "tvOS"
        case "audioOS": return "HomePod"
        case "AirPods": return "AirPods"
        case "iPadOS": return "iPad"
        default: return key
        }
    }

    private func rebuildAllCaches() {
        let opts = buildOptions
        let releases = Array(allReleases)
        let list = RoadmapSeriesBuilder.listSeries(
            from: releases,
            osFilter: roadmapOS,
            options: opts
        )
        seriesListCache = list
        if selectedSeriesKey == nil || list.allSatisfy({ $0.key != selectedSeriesKey }) {
            selectedSeriesKey = list.first?.key
        }

        var next: [String: RoadmapSeriesGraph] = [:]
        if let key = selectedSeriesKey ?? list.first?.key,
           let graph = buildGraph(for: key, options: opts, releases: releases)
        {
            next[key] = graph
        }
        graphCache = next

        let warm = list.prefix(5).map(\.key).filter { next[$0] == nil }
        guard !warm.isEmpty else { return }
        Task(priority: .utility) { @MainActor in
            var map = graphCache
            for key in warm {
                if let graph = buildGraph(for: key, options: opts, releases: releases) {
                    map[key] = graph
                }
            }
            graphCache = map
        }
    }

    private func buildGraph(
        for key: String,
        options: RoadmapBuildOptions? = nil,
        releases: [FirmwareRelease]? = nil
    ) -> RoadmapSeriesGraph? {
        let opts = options ?? buildOptions
        let source = releases ?? Array(allReleases)
        return RoadmapSeriesBuilder.buildGraph(
            from: source,
            seriesKey: key,
            options: opts
        )
    }

    private func selectSeries(_ key: String) {
        selectedSeriesKey = key
        selection = nil
        if graphCache[key] == nil, let graph = buildGraph(for: key) {
            var map = graphCache
            map[key] = graph
            graphCache = map
        }
    }

    private func fetchPublicBetaRSS() async {
        do {
            let hits = try await DevRSSClient.shared.fetchPublicBetaHits()
            await MainActor.run {
                PublicBetaIndex.shared.mergeHits(hits)
                rebuildAllCaches()
            }
        } catch {
            // non-fatal
        }
    }

    private var refreshBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(progress.phase.isEmpty ? "正在刷新…" : progress.phase)
                .font(.subheadline.weight(.medium))
            if let fraction = progress.fraction {
                ProgressView(value: fraction)
            } else {
                ProgressView()
            }
        }
        .padding(14)
        .frame(maxWidth: 340, alignment: .leading)
        .background { GlassChrome.panelBackground(cornerRadius: 16) }
    }

    private func refreshCatalog() async {
        isRefreshing = true
        bannerMessage = nil
        progress = IngestProgress(phase: "准备…", fraction: 0, recordsImported: 0)
        selection = nil
        do {
            let report = try await FirmwareIngestor().ingestCatalog(modelContext: modelContext) { p in
                progress = p
            }
            rebuildAllCaches()
            bannerIsError = false
            bannerMessage = report.message
            Task {
                try? await Task.sleep(for: .seconds(6))
                if !bannerIsError { bannerMessage = nil }
            }
        } catch {
            bannerIsError = true
            bannerMessage = "刷新失败：\(error.localizedDescription)"
        }
        isRefreshing = false
    }
}

#Preview {
    ContentView()
        .modelContainer(
            for: [FirmwareRelease.self, FirmwareAsset.self, IngestSnapshot.self],
            inMemory: true
        )
}
