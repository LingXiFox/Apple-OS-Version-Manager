// Offline logic tests compiled AGAINST PRODUCTION SOURCES (no hand-copied logic).
// Run: scripts/run_tests.sh
//
// Covers: SeriesIdentity, ReleaseChannel.derive, RoadmapLane mapping,
// RoadmapSeriesBuilder (listSeries / buildGraph / layout / sorting).

import Foundation

var failures = 0

func check(_ condition: Bool, _ label: String) {
    if condition {
        print("PASS \(label)")
    } else {
        print("FAIL \(label)")
        failures += 1
    }
}

func day(_ raw: String) -> Date? {
    Formatters.parseUTCDay(raw)
}

// MARK: - SeriesIdentity

check(SeriesIdentity.major(from: "26.5.2") == 26, "major from 26.5.2")
check(SeriesIdentity.major(from: "26.0 beta 4") == 26, "major from 26.0 beta 4")
check(SeriesIdentity.major(from: "26.3.1 (a)") == 26, "major from 26.3.1 (a)")
check(SeriesIdentity.major(from: "18.7.1") == 18, "major from 18.7.1")
check(SeriesIdentity.major(from: "iOS 26") == 26, "major fallback token")
check(SeriesIdentity.major(from: "") == nil, "major from empty")
check(SeriesIdentity.seriesKey(osStr: "iOS", major: 26) == "iOS/26", "seriesKey format")
let parsedKey = SeriesIdentity.parseKey("iOS/26")
check(parsedKey?.osStr == "iOS" && parsedKey?.major == 26, "parseKey round-trip")

// MARK: - ReleaseChannel.derive priority

check(
    ReleaseChannel.derive(
        beta: true, rc: true, rsr: true, bsi: true, isInternal: true,
        uniqueBuild: nil, key: nil
    ) == .internalBuild,
    "derive: internal wins"
)
check(
    ReleaseChannel.derive(
        beta: true, rc: true, rsr: true, bsi: true, isInternal: false,
        uniqueBuild: nil, key: nil
    ) == .bsi,
    "derive: bsi over rsr/rc/beta"
)
check(
    ReleaseChannel.derive(
        beta: true, rc: false, rsr: true, bsi: false, isInternal: false,
        uniqueBuild: nil, key: nil
    ) == .rsr,
    "derive: rsr over beta"
)
check(
    ReleaseChannel.derive(
        beta: true, rc: false, rsr: false, bsi: false, isInternal: false,
        uniqueBuild: "23A340-RC", key: nil
    ) == .rc,
    "derive: -RC uniqueBuild promotes to rc"
)
check(
    ReleaseChannel.derive(
        beta: true, rc: false, rsr: false, bsi: false, isInternal: false,
        uniqueBuild: nil, key: nil
    ) == .beta,
    "derive: plain beta"
)
check(
    ReleaseChannel.derive(
        beta: false, rc: false, rsr: false, bsi: false, isInternal: false,
        uniqueBuild: nil, key: nil
    ) == .release,
    "derive: default release"
)

// MARK: - RoadmapLane mapping

check(RoadmapLane.from(channel: .beta) == .devBeta, "lane: beta → dev")
check(RoadmapLane.from(channel: .publicBeta) == .devBeta, "lane: public beta shares dev lane")
check(RoadmapLane.from(channel: .rc) == .release, "lane: rc → release")
check(RoadmapLane.from(channel: .bsi) == .security, "lane: bsi → security")
check(RoadmapLane.from(channel: .internalBuild) == nil, "lane: internal → nil")
check(RoadmapLane.allCases.count == 3, "lane: three lanes total")

// MARK: - SDK / Simulator filter

check(
    RoadmapSeriesBuilder.isSDKOrSimulator(version: "26.0 beta SDK", build: "23A5260k"),
    "sdk filter: version SDK"
)
check(
    RoadmapSeriesBuilder.isSDKOrSimulator(version: "26.0", build: "23A5260k-SDK"),
    "sdk filter: build -SDK"
)
check(
    RoadmapSeriesBuilder.isSDKOrSimulator(version: "26.0", build: "23A5260k-sim"),
    "sdk filter: build -sim"
)
check(
    !RoadmapSeriesBuilder.isSDKOrSimulator(version: "26.0 beta 2", build: "23A5276f"),
    "sdk filter: device build passes"
)

// MARK: - Graph building (production pipeline, synthetic catalog)

func summary(
    _ os: String,
    _ version: String,
    _ build: String,
    _ channel: ReleaseChannel,
    _ released: String?
) -> ReleaseSummary {
    ReleaseSummary(
        id: "\(os)|\(build)",
        osStr: os,
        version: version,
        build: build,
        displayBuild: build,
        channel: channel,
        releasedAt: released.flatMap(day),
        isCurrent: false,
        seriesMajor: nil,
        seriesKey: nil
    )
}

let catalog: [ReleaseSummary] = [
    summary("iOS", "26.0 beta 1", "23A5260n", .beta, "2025-06-09"),
    summary("iOS", "26.0 beta SDK", "23A5260k-SDK", .beta, "2025-06-10"),
    summary("iOS", "26.0 beta 2", "23A5276f", .beta, "2025-06-23"),
    summary("iOS", "26.0 RC", "23A340", .rc, "2025-09-09"),
    summary("iOS", "26.0", "23A341", .release, "2025-09-15"),
    summary("iOS", "26.3.1", "23D75", .release, "2026-03-10"),
    summary("iOS", "26.3.1 (a)", "23D771330a", .bsi, "2026-03-17"),
    summary("iOS", "18.7.1", "22H31", .release, "2025-09-29"),
    summary("iOS", "27.0 beta 4", "24A5390f", .beta, "2026-07-20"),
]

let seriesList = RoadmapSeriesBuilder.listSeries(from: catalog, osFilter: "iOS")
check(seriesList.count == 3, "listSeries: 3 series")
check(seriesList.first?.key == "iOS/27", "listSeries: newest major first")
check(
    seriesList.first(where: { $0.key == "iOS/26" })?.nodeCount == 6,
    "listSeries: SDK build filtered from iOS/26"
)

guard let graph = RoadmapSeriesBuilder.buildGraph(
    from: catalog,
    seriesKey: "iOS/26"
) else {
    print("FAIL buildGraph returned nil")
    exit(1)
}

check(graph.info.key == "iOS/26", "graph: info key")
check(graph.nodes.count == 6, "graph: 6 device nodes")
check(
    !graph.nodes.contains { $0.lane == .devBeta && $0.channel == .release },
    "graph: lanes follow channels"
)

let rcEntryEdge = graph.edges.contains { edge in
    edge.kind == .branch && edge.toID == "iOS|23A340"
}
check(rcEntryEdge, "graph: last beta merges into first RC")

let bsiEdge = graph.edges.contains { edge in
    edge.kind == .branch && edge.toID == "iOS|23D771330a"
}
check(bsiEdge, "graph: BSI branches from base release")

// MARK: - Layout invariants

let laidOut = RoadmapSeriesBuilder.layout(graph, viewportHeight: 800)
check(laidOut.nodeFrames.count == graph.nodes.count, "layout: one frame per node")
check(laidOut.contentSize.width > 0 && laidOut.contentSize.height > 0, "layout: content size")
check(laidOut.dateTicks.count == 6, "layout: one tick per unique day")

var laneOverlap = false
for lane in RoadmapLane.allCases {
    let frames = laidOut.nodeFrames
        .filter { $0.node.lane == lane }
        .map(\.frame)
        .sorted { $0.minX < $1.minX }
    for i in 0 ..< max(0, frames.count - 1) where frames[i].maxX > frames[i + 1].minX {
        laneOverlap = true
    }
}
check(!laneOverlap, "layout: no overlap within a lane")

// MARK: - Sorting

let sortedNewest = graph.nodes.sorted(by: RoadmapSeriesBuilder.nodeSortNewestFirst)
check(
    sortedNewest.first?.releasedAt == day("2026-03-17"),
    "sort: newest first for sidebar"
)
let sortedCanvas = graph.nodes.sorted(by: RoadmapSeriesBuilder.nodeSort)
check(
    sortedCanvas.first?.releasedAt == day("2025-06-09"),
    "sort: oldest first for canvas"
)

// MARK: - Result

if failures > 0 {
    print("\n\(failures) check(s) FAILED")
    exit(1)
}
print("\nAll checks passed.")
