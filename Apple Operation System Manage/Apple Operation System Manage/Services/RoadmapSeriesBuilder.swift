//
//  RoadmapSeriesBuilder.swift
//  Apple Operation System Manage
//

import CoreGraphics
import Foundation

// MARK: - Graph model

struct RoadmapSeriesInfo: Identifiable, Hashable, Sendable {
    var id: String { key }
    let key: String
    let osStr: String
    let major: Int
    let nodeCount: Int

    var title: String {
        SeriesIdentity.displayTitle(osStr: osStr, major: major)
    }
}

struct RoadmapNode: Identifiable, Hashable {
    let id: String
    let releaseID: String
    let lane: RoadmapLane
    let version: String
    let build: String
    let releasedAt: Date?
    let isCurrent: Bool
    let channel: ReleaseChannel
    /// True when this is a synthetic public-lane copy of a beta release.
    let isVirtualPublic: Bool
}

struct RoadmapEdge: Identifiable, Hashable {
    var id: String { "\(fromID)->\(toID):\(kind.rawValue)" }
    let fromID: String
    let toID: String
    let kind: Kind

    enum Kind: String, Hashable {
        case sequential
        case branch
    }
}

struct RoadmapSeriesGraph {
    let info: RoadmapSeriesInfo
    let nodes: [RoadmapNode]
    let edges: [RoadmapEdge]
}

nonisolated struct RoadmapFocusRequest: Equatable, Sendable {
    let nodeID: String
    let sequence: Int
}

struct RoadmapLayoutMetrics {
    var cardWidth: CGFloat = 112
    var cardHeight: CGFloat = 50
    var laneHeight: CGFloat = 110
    /// Reserved at left of *content* for labels (viewport chrome draws labels separately).
    var laneHeaderWidth: CGFloat = 0
    var minNodeSpacing: CGFloat = 16
    var horizontalPadding: CGFloat = 80
    var topPadding: CGFloat = 56
    var timeAxisHeight: CGFloat = 36
    /// Pixels per day on the shared time axis (after auto-fit).
    var pxPerDay: CGFloat = 36

    var contentHeight: CGFloat {
        topPadding + timeAxisHeight + CGFloat(RoadmapLane.allCases.count) * laneHeight + 48
    }

    func laneCenterY(_ lane: RoadmapLane) -> CGFloat {
        topPadding + timeAxisHeight + CGFloat(lane.rawValue) * laneHeight + laneHeight / 2
    }
}

struct RoadmapNodeFrame: Identifiable {
    var id: String { node.id }
    let node: RoadmapNode
    let frame: CGRect
}

struct RoadmapEdgePath: Identifiable {
    var id: String { edge.id }
    let edge: RoadmapEdge
    let start: CGPoint
    let end: CGPoint
    /// Intermediate points for orthogonal (right-angle) polylines.
    var via: [CGPoint] = []
}

struct RoadmapLaidOutSeries {
    let graph: RoadmapSeriesGraph
    let metrics: RoadmapLayoutMetrics
    let nodeFrames: [RoadmapNodeFrame]
    let edgePaths: [RoadmapEdgePath]
    let contentSize: CGSize
    let dateTicks: [(date: Date, x: CGFloat)]
}

nonisolated struct RoadmapBuildOptions: Sendable {
    var includeSDKSimulator: Bool = false
    /// When true, duplicate beta releases onto public lane if PublicBetaIndex matches.
    var materializePublicLane: Bool = true
}

// MARK: - Builder

enum RoadmapSeriesBuilder {
    static func listSeries(
        from releases: [FirmwareRelease],
        osFilter: String?,
        options: RoadmapBuildOptions = RoadmapBuildOptions()
    ) -> [RoadmapSeriesInfo] {
        var counts: [String: (os: String, major: Int, count: Int)] = [:]

        for release in releases {
            if let osFilter, release.osStr != osFilter { continue }
            if !options.includeSDKSimulator, isSDKOrSimulator(release) { continue }
            let major = release.seriesMajor ?? SeriesIdentity.major(from: release.version)
            guard let major else { continue }
            let key = release.seriesKey ?? SeriesIdentity.seriesKey(osStr: release.osStr, major: major)
            var entry = counts[key] ?? (release.osStr, major, 0)
            entry.count += 1
            counts[key] = entry
        }

        return counts.map { key, value in
            RoadmapSeriesInfo(
                key: key,
                osStr: value.os,
                major: value.major,
                nodeCount: value.count
            )
        }
        .sorted { lhs, rhs in
            if lhs.osStr != rhs.osStr { return lhs.osStr < rhs.osStr }
            return lhs.major > rhs.major
        }
    }

    @MainActor
    static func buildGraph(
        from releases: [FirmwareRelease],
        seriesKey: String,
        options: RoadmapBuildOptions = RoadmapBuildOptions(),
        publicBetas: PublicBetaSnapshot = .empty
    ) -> RoadmapSeriesGraph? {
        guard let parsed = SeriesIdentity.parseKey(seriesKey) else { return nil }

        var nodes: [RoadmapNode] = []
        nodes.reserveCapacity(96)

        // Device betas are retained in the developer lane. Confirmed public releases become
        // separate nodes with their own version label and publication date.
        var deviceBetas: [FirmwareRelease] = []

        for release in releases {
            let major = release.seriesMajor ?? SeriesIdentity.major(from: release.version)
            let key = release.seriesKey
                ?? major.map { SeriesIdentity.seriesKey(osStr: release.osStr, major: $0) }
            guard key == seriesKey else { continue }
            if !options.includeSDKSimulator, isSDKOrSimulator(release) { continue }

            // Primary placement
            if let lane = RoadmapLane.from(
                channel: release.channel,
                version: release.version,
                forcePublic: false
            ) {
                // Real "public beta" strings → public lane only; ordinary betas → dev.
                let primaryLane: RoadmapLane = {
                    if looksPublicVersion(release.version) || release.channel == .publicBeta {
                        return .publicBeta
                    }
                    if release.channel == .beta { return .devBeta }
                    return lane
                }()

                nodes.append(
                    RoadmapNode(
                        id: release.id,
                        releaseID: release.id,
                        lane: primaryLane,
                        version: release.version,
                        build: release.displayBuild,
                        releasedAt: release.releasedAt,
                        isCurrent: release.isCurrent,
                        channel: release.channel,
                        isVirtualPublic: false
                    )
                )

                if primaryLane == .devBeta {
                    deviceBetas.append(release)
                }
            }
        }

        // Public Beta only when a checked seed or a live exact-build record confirms it.
        if options.materializePublicLane {
            let sortedBetas = deviceBetas.sorted { a, b in
                switch (a.releasedAt, b.releasedAt) {
                case let (ad?, bd?): return ad < bd
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.version < b.version
                }
            }

            for release in sortedBetas {
                let record =
                    publicBetas.record(osStr: release.osStr, build: release.build)
                    ?? publicBetas.record(osStr: release.osStr, build: release.displayBuild)
                guard let record else { continue }
                let publicID = "\(release.id)#public"
                guard !nodes.contains(where: { $0.id == publicID }) else { continue }
                guard nodes.contains(where: { $0.releaseID == release.id && $0.lane == .devBeta })
                else { continue }

                nodes.append(
                    RoadmapNode(
                        id: publicID,
                        releaseID: release.id,
                        lane: .publicBeta,
                        version: record.displayVersion,
                        build: record.build,
                        releasedAt: record.releasedAt ?? release.releasedAt,
                        isCurrent: false,
                        channel: .publicBeta,
                        isVirtualPublic: true
                    )
                )
            }
        }

        var seenIDs = Set<String>()
        nodes = nodes.filter { seenIDs.insert($0.id).inserted }

        guard !nodes.isEmpty else { return nil }

        var edges: [RoadmapEdge] = []

        // Each lane is one uninterrupted left-to-right stream. The graph never wraps to a
        // second row; a long series grows horizontally and is navigated by pan/zoom.
        for lane in RoadmapLane.allCases {
            let ordered = nodes.filter { $0.lane == lane }.sorted(by: nodeSort)
            for i in 0 ..< max(0, ordered.count - 1) {
                edges.append(
                    RoadmapEdge(
                        fromID: ordered[i].id,
                        toID: ordered[i + 1].id,
                        kind: .sequential
                    )
                )
            }
        }

        // Same build: Developer Beta -> confirmed Public Beta.
        let byRelease = Dictionary(grouping: nodes, by: \.releaseID)
        for (_, group) in byRelease {
            if let dev = group.first(where: { $0.lane == .devBeta }),
               let pub = group.first(where: { $0.lane == .publicBeta })
            {
                edges.append(
                    RoadmapEdge(fromID: dev.id, toID: pub.id, kind: .branch)
                )
            }
        }

        // Per marketing train (26.0, 26.1, ...), merge the final Public/Developer Beta into
        // the first RC, or directly into the first release when no RC exists.
        let releaseNodes = nodes.filter { $0.lane == .release }.sorted(by: nodeSort)
        let publicBetas = nodes.filter { $0.lane == .publicBeta }.sorted(by: nodeSort)
        let devBetas = nodes.filter { $0.lane == .devBeta }.sorted(by: nodeSort)

        let formalByTrack = Dictionary(grouping: releaseNodes) { marketingTrack($0.version) }
        for (track, formalNodes) in formalByTrack {
            guard let track else { continue }
            let orderedFormal = formalNodes.sorted(by: nodeSort)
            guard let entry = orderedFormal.first(where: { $0.channel == .rc }) ?? orderedFormal.first,
                  let entryDate = entry.releasedAt
            else { continue }

            let priorPublic = publicBetas.last {
                marketingTrack($0.version) == track && ($0.releasedAt ?? .distantPast) <= entryDate
            }
            let priorDev = devBetas.last {
                marketingTrack($0.version) == track && ($0.releasedAt ?? .distantPast) <= entryDate
            }
            if let prior = priorPublic ?? priorDev {
                edges.append(RoadmapEdge(fromID: prior.id, toID: entry.id, kind: .branch))
            }
        }

        // BSI/RSR branches from the matching base release, not merely the nearest date.
        let securityNodes = nodes.filter { $0.lane == .security }.sorted(by: nodeSort)
        for sec in securityNodes {
            guard let secDate = sec.releasedAt else { continue }
            let baseVersion = versionNumber(sec.version)
            let exact = releaseNodes.last {
                versionNumber($0.version) == baseVersion
                    && ($0.releasedAt ?? .distantPast) <= secDate
            }
            let sameTrack = releaseNodes.last {
                marketingTrack($0.version) == marketingTrack(sec.version)
                    && ($0.releasedAt ?? .distantPast) <= secDate
            }
            if let prior = exact ?? sameTrack {
                edges.append(RoadmapEdge(fromID: prior.id, toID: sec.id, kind: .branch))
            }
        }

        // Deduplicate edges
        var edgeSeen = Set<String>()
        edges = edges.filter { edgeSeen.insert($0.id).inserted }

        let info = RoadmapSeriesInfo(
            key: seriesKey,
            osStr: parsed.osStr,
            major: parsed.major,
            nodeCount: nodes.count
        )
        return RoadmapSeriesGraph(info: info, nodes: nodes, edges: edges)
    }

    /// Shared real-time X axis + per-lane non-overlap sweep + viewport-filling lane height.
    static func layout(
        _ graph: RoadmapSeriesGraph,
        metrics: RoadmapLayoutMetrics = RoadmapLayoutMetrics(),
        viewportHeight: CGFloat? = nil
    ) -> RoadmapLaidOutSeries {
        var metrics = metrics
        let dated = graph.nodes.compactMap(\.releasedAt)
        let minDate = dated.min() ?? Date()
        let maxDate = dated.max() ?? minDate.addingTimeInterval(86_400)
        let spanSeconds = max(maxDate.timeIntervalSince(minDate), 86_400)
        let spanDays = max(spanSeconds / 86_400, 1)

        // Fill vertical space: 4 lanes use almost the whole viewport.
        if let vh = viewportHeight, vh > 240 {
            let bottomPad: CGFloat = 36
            let usable = max(280, vh - metrics.topPadding - metrics.timeAxisHeight - bottomPad)
            metrics.laneHeight = max(78, usable / CGFloat(RoadmapLane.allCases.count))
        }

        // —— Global time slots (all lanes share one X clock) ——
        // Per-lane push was wrong: beta lane got stretched right so “beta 9” sat past RC.
        // Instead: unique dates → X positions with min spacing; every node on that date shares X.
        let minStep = metrics.cardWidth + metrics.minNodeSpacing
        let pureScale = max(10 as CGFloat, min(48, 5200 / CGFloat(spanDays)))

        // Collect unique dates (day resolution) in chronological order.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        func dayStart(_ d: Date) -> Date {
            cal.startOfDay(for: d)
        }

        var uniqueDays: [Date] = []
        var daySeen = Set<TimeInterval>()
        var nodeCountByDayLane: [String: Int] = [:]
        for node in graph.nodes {
            guard let d = node.releasedAt else { continue }
            let s = dayStart(d)
            let t = s.timeIntervalSince1970
            if daySeen.insert(t).inserted {
                uniqueDays.append(s)
            }
            let countKey = "\(t)|\(node.lane.rawValue)"
            nodeCountByDayLane[countKey, default: 0] += 1
        }
        uniqueDays.sort()

        // Assign one variable-width column per day. A day with multiple nodes in one lane
        // reserves enough horizontal slots so cards never overlap or force a wrapped row.
        var xForDay: [TimeInterval: CGFloat] = [:]
        var cursor = metrics.horizontalPadding
        for day in uniqueDays {
            let timestamp = day.timeIntervalSince1970
            let ideal =
                metrics.horizontalPadding
                + CGFloat(day.timeIntervalSince(minDate) / 86_400) * pureScale
            let x = max(ideal, cursor)
            xForDay[timestamp] = x
            let slots = RoadmapLane.allCases.reduce(1) { partial, lane in
                max(partial, nodeCountByDayLane["\(timestamp)|\(lane.rawValue)", default: 0])
            }
            cursor = x + CGFloat(slots) * minStep
        }
        metrics.pxPerDay = pureScale

        // Same-day, same-lane fan-out (only after shared day X)
        var sameDayLaneIndex: [String: Int] = [:]

        var xByID: [String: CGFloat] = [:]
        for node in graph.nodes {
            let base: CGFloat
            if let d = node.releasedAt {
                let day = dayStart(d)
                base = xForDay[day.timeIntervalSince1970] ?? idealXFallback(d, minDate, pureScale, metrics)
            } else {
                base = cursor
            }

            var x = base
            if let d = node.releasedAt {
                let key = "\(node.lane.rawValue)-\(dayStart(d).timeIntervalSince1970)"
                let idx = sameDayLaneIndex[key, default: 0]
                sameDayLaneIndex[key] = idx + 1
                x += CGFloat(idx) * minStep
            }
            xByID[node.id] = x
        }

        var frames: [RoadmapNodeFrame] = []
        var contentWidth = metrics.horizontalPadding * 2 + metrics.cardWidth
        for node in graph.nodes {
            let x = xByID[node.id] ?? metrics.horizontalPadding
            let y =
                metrics.topPadding
                + metrics.timeAxisHeight
                + CGFloat(node.lane.rawValue) * metrics.laneHeight
                + (metrics.laneHeight - metrics.cardHeight) / 2
            let rect = CGRect(x: x, y: y, width: metrics.cardWidth, height: metrics.cardHeight)
            frames.append(RoadmapNodeFrame(node: node, frame: rect))
            contentWidth = max(contentWidth, rect.maxX + metrics.horizontalPadding)
        }

        contentWidth = max(contentWidth, cursor + metrics.horizontalPadding)

        var frameByID: [String: CGRect] = [:]
        for f in frames { frameByID[f.id] = f.frame }

        // Orthogonal (right-angle) edges; sequential = straight horizontal when possible.
        var edgePaths: [RoadmapEdgePath] = []
        // Stagger horizontal run of branch elbows so parallel lines don't stack.
        var branchSlot = 0
        for edge in graph.edges {
            guard let a = frameByID[edge.fromID], let b = frameByID[edge.toID] else { continue }
            let start: CGPoint
            let end: CGPoint
            var via: [CGPoint] = []

            switch edge.kind {
            case .sequential:
                start = CGPoint(x: a.maxX, y: a.midY)
                end = CGPoint(x: max(b.minX, start.x + 4), y: b.midY)
                // If Y equal (same lane), single horizontal segment.
                if abs(a.midY - b.midY) < 0.5 {
                    // straight
                } else {
                    let midX = (start.x + end.x) / 2
                    via = [CGPoint(x: midX, y: start.y), CGPoint(x: midX, y: end.y)]
                }
            case .branch:
                if b.minX >= a.maxX + 8 {
                    start = CGPoint(x: a.maxX, y: a.midY)
                    end = CGPoint(x: b.minX, y: b.midY)
                    let midX = (start.x + end.x) / 2
                    via = [
                        CGPoint(x: midX, y: start.y),
                        CGPoint(x: midX, y: end.y),
                    ]
                } else {
                    if a.midY <= b.midY {
                        start = CGPoint(x: a.midX, y: a.maxY)
                        end = CGPoint(x: b.midX, y: b.minY)
                    } else {
                        start = CGPoint(x: a.midX, y: a.minY)
                        end = CGPoint(x: b.midX, y: b.maxY)
                    }
                    if abs(start.x - end.x) >= 2 {
                        let slot = CGFloat(branchSlot % 4) * 8 - 12
                        branchSlot += 1
                        let midY = (start.y + end.y) / 2 + slot
                        via = [
                            CGPoint(x: start.x, y: midY),
                            CGPoint(x: end.x, y: midY),
                        ]
                    }
                }
            }
            edgePaths.append(
                RoadmapEdgePath(edge: edge, start: start, end: end, via: via)
            )
        }

        // Date tick for every unique day (use laid-out X so ticks track cards).
        var ticks: [(Date, CGFloat)] = []
        var seenDayTick = Set<TimeInterval>()
        for day in uniqueDays {
            let t = day.timeIntervalSince1970
            guard seenDayTick.insert(t).inserted else { continue }
            if let x = xForDay[t] {
                ticks.append((day, x))
            }
        }

        let size = CGSize(width: contentWidth, height: metrics.contentHeight)
        return RoadmapLaidOutSeries(
            graph: graph,
            metrics: metrics,
            nodeFrames: frames,
            edgePaths: edgePaths,
            contentSize: size,
            dateTicks: ticks
        )
    }

    // MARK: - Helpers

    static func isSDKOrSimulator(_ release: FirmwareRelease) -> Bool {
        isSDKOrSimulator(version: release.version, build: release.displayBuild)
    }

    static func isSDKOrSimulator(version: String, build: String) -> Bool {
        let blob = "\(version) \(build)".lowercased()
        if blob.contains("simulator") { return true }
        if blob.contains(" sdk") || blob.hasPrefix("sdk") || blob.contains("-sdk") { return true }
        if build.lowercased().hasSuffix("-sim") { return true }
        if build.lowercased().contains("-sdk") { return true }
        if version.localizedCaseInsensitiveContains("SDK") { return true }
        return false
    }

    private static func looksPublicVersion(_ version: String) -> Bool {
        let lower = version.lowercased()
        return lower.contains("public beta") || lower.contains("publicbeta") || lower.contains("公测")
    }

    private static func versionNumber(_ version: String) -> String? {
        guard let range = version.range(of: #"\d{1,2}(?:\.\d+)+"#, options: .regularExpression)
        else { return nil }
        return String(version[range])
    }

    private static func marketingTrack(_ version: String) -> String? {
        guard let number = versionNumber(version) else { return nil }
        let parts = number.split(separator: ".", maxSplits: 2)
        guard parts.count >= 2 else { return nil }
        return "\(parts[0]).\(parts[1])"
    }

    private static func idealXFallback(
        _ date: Date,
        _ minDate: Date,
        _ pureScale: CGFloat,
        _ metrics: RoadmapLayoutMetrics
    ) -> CGFloat {
        metrics.horizontalPadding + CGFloat(date.timeIntervalSince(minDate) / 86_400) * pureScale
    }

    private static func nodeSort(_ a: RoadmapNode, _ b: RoadmapNode) -> Bool {
        switch (a.releasedAt, b.releasedAt) {
        case let (ad?, bd?):
            if ad != bd { return ad < bd }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            break
        }
        if a.version != b.version {
            return a.version.localizedStandardCompare(b.version) == .orderedAscending
        }
        return a.build.localizedStandardCompare(b.build) == .orderedAscending
    }
}
