//
//  ContentView.swift
//  Apple Operation System Manage
//
//  Full-bleed canvas + floating glass sidebar.
//

import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: String?
    @State private var roadmapOS = "iOS"
    @State private var selectedSeriesKey: String?
    @State private var showSDKSimulator = false
    @State private var sidebarCollapsed = false
    @State private var roadmapSearchText = ""
    @State private var focusedRoadmapNodeID: String?
    @State private var roadmapFocusSequence = 0
    @State private var roadmapFocusRequest: RoadmapFocusRequest?

    @State private var isRefreshing = false
    @State private var automaticSyncScheduled = false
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

    private var selectedRoadmapNode: RoadmapNode? {
        guard let focusedRoadmapNodeID else { return nil }
        return activeGraph?.nodes.first(where: { $0.id == focusedRoadmapNodeID })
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

    private var activeRoadmapNodes: [RoadmapNode] {
        (activeGraph?.nodes ?? []).sorted { lhs, rhs in
            switch (lhs.releasedAt, rhs.releasedAt) {
            case let (left?, right?) where left != right:
                return left > right
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                if lhs.version != rhs.version {
                    return lhs.version.localizedStandardCompare(rhs.version) == .orderedDescending
                }
                if lhs.lane != rhs.lane {
                    return lhs.lane.rawValue < rhs.lane.rawValue
                }
                return lhs.build.localizedStandardCompare(rhs.build) == .orderedDescending
            }
        }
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
        GlassEffectContainer(spacing: 12) {
            ZStack {
                stageLayer
                sidebarLayer
                detailLayer
                collapseButtonLayer
                toastLayer
            }
        }
        .onAppear {
            rebuildAllCaches()
            Task { await fetchPublicBetaRSS() }
            scheduleAutomaticCatalogSyncIfNeeded()
        }
        .onChange(of: allReleases.count) { _, _ in rebuildAllCaches() }
        .onChange(of: roadmapOS) { _, _ in
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                selectedSeriesKey = nil
                selection = nil
                focusedRoadmapNodeID = nil
                roadmapFocusRequest = nil
                rebuildAllCaches()
            }
        }
        .onChange(of: showSDKSimulator) { _, _ in rebuildAllCaches() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                scheduleAutomaticCatalogSyncIfNeeded()
            }
        }
    }

    // MARK: - Layers

    private var stageLayer: some View {
        SeriesRoadmapView(
            graph: activeGraph,
            focusedNodeID: $focusedRoadmapNodeID,
            sidebarCollapsed: $sidebarCollapsed,
            seriesKey: activeSeriesKey,
            focusRequest: roadmapFocusRequest,
            onSelectNode: focusRoadmapNode
        )
        .ignoresSafeArea()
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
        if let release = selectedRelease {
            HStack {
                Spacer()
                FloatingDetailPanel(release: release, roadmapNode: selectedRoadmapNode) {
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
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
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
                    .liquidGlassSurface(
                        cornerRadius: 12,
                        tint: bannerIsError ? Color.red.opacity(0.18) : nil,
                        interactive: true
                    )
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
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("收起侧栏")
            }
            .padding(16)

            Divider().opacity(0.3)

            RoadmapSidebarContent(
                platforms: platformChoices,
                selectedPlatform: $roadmapOS,
                series: seriesListCache,
                selectedSeriesKey: activeSeriesKey,
                nodes: activeRoadmapNodes,
                focusedNodeID: focusedRoadmapNodeID,
                searchText: $roadmapSearchText,
                showSDKSimulator: $showSDKSimulator,
                publicBetaStatus: publicBetaStatusLine,
                localCount: allReleases.count,
                currentCount: currentCount,
                snapshotMessage: snapshots.first?.lastMessage,
                onSelectSeries: selectSeries,
                onSelectNode: focusRoadmapNode
            )
            .frame(maxHeight: .infinity)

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
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(isRefreshing)
            .padding(14)
        }
        .frame(width: GlassChrome.sidebarWidth)
        .frame(maxHeight: .infinity)
        .liquidGlassSurface(interactive: true)
    }

    // MARK: - Cache / data

    private var publicBetaStatusLine: String {
        let n = PublicBetaIndex.shared.recordCount
        let sources = PublicBetaIndex.shared.lastSources
        if sources.isEmpty {
            return "公测索引 \(n)（seed）"
        }
        return "公测索引 \(n) · \(sources.joined(separator: "+"))"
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
            options: opts,
            publicBetas: PublicBetaIndex.shared.snapshot()
        )
    }

    private func selectSeries(_ key: String) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            selectedSeriesKey = key
            selection = nil
            focusedRoadmapNodeID = nil
            roadmapFocusRequest = nil
        }
        if graphCache[key] == nil, let graph = buildGraph(for: key) {
            var map = graphCache
            map[key] = graph
            graphCache = map
        }
    }

    private func focusRoadmapNode(_ node: RoadmapNode) {
        selection = node.releaseID
        focusedRoadmapNodeID = node.id
        roadmapFocusSequence += 1
        roadmapFocusRequest = RoadmapFocusRequest(
            nodeID: node.id,
            sequence: roadmapFocusSequence
        )
    }

    private let automaticCatalogRefreshInterval: TimeInterval = 6 * 60 * 60

    private func scheduleAutomaticCatalogSyncIfNeeded() {
        guard !automaticSyncScheduled, !isRefreshing else { return }
        if let lastSuccessAt = snapshots.first?.lastSuccessAt,
           Date().timeIntervalSince(lastSuccessAt) < automaticCatalogRefreshInterval
        {
            return
        }

        automaticSyncScheduled = true
        Task {
            await refreshCatalog(isAutomatic: true)
            automaticSyncScheduled = false
        }
    }

    private func fetchPublicBetaRSS() async {
        do {
            let records = try await DevRSSClient.shared.fetchPublicBetaRecords()
            await MainActor.run {
                PublicBetaIndex.shared.replaceLive(records: records)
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
        .liquidGlassSurface(cornerRadius: 16)
    }

    private func refreshCatalog(isAutomatic: Bool = false) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        bannerMessage = nil
        progress = IngestProgress(phase: "准备…", fraction: 0, recordsImported: 0)
        if !isAutomatic {
            selection = nil
        }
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
