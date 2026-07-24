//
//  SeriesRoadmapView.swift
//  Apple Operation System Manage
//
//  Full-bleed time canvas: real-time X, anti-overlap, orthogonal edges,
//  viewport-filling lanes, scroll-wheel zoom, drag pan.
//

import AppKit
import SwiftUI

struct SeriesRoadmapView: View {
    /// Prebuilt graph (cheap). Layout runs with live viewport height.
    let graph: RoadmapSeriesGraph?
    @Binding var focusedNodeID: String?
    @Binding var sidebarCollapsed: Bool
    var seriesKey: String?
    var focusRequest: RoadmapFocusRequest?
    var onSelectNode: (RoadmapNode) -> Void

    @Environment(\.colorScheme) private var colorScheme

    @State private var zoom: CGFloat = 1.0
    @State private var zoomAtGestureStart: CGFloat = 1.0
    @State private var pan: CGSize = .zero
    @State private var panStart: CGSize = .zero
    @State private var isPanning = false
    @State private var lastSeriesKey: String?
    @State private var scrollMonitor: Any?

    private let minZoom: CGFloat = 0.3
    private let maxZoom: CGFloat = 3.0

    var body: some View {
        GeometryReader { geo in
            let laidOut: RoadmapLaidOutSeries? = {
                guard let graph else { return nil }
                return RoadmapSeriesBuilder.layout(
                    graph,
                    viewportHeight: geo.size.height
                )
            }()

            ZStack {
                canvasBackground.ignoresSafeArea()

                InfiniteGridBackground(
                    offset: pan,
                    zoom: zoom,
                    colorScheme: colorScheme
                )

                if let laidOut, !laidOut.nodeFrames.isEmpty {
                    timelineWorld(laidOut, viewport: geo.size)
                        .scaleEffect(zoom, anchor: .topLeading)
                        .offset(x: pan.width, y: pan.height)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                        .clipped()
                        .contentShape(Rectangle())
                        .gesture(panGesture)
                        .simultaneousGesture(magnifyGesture)

                    laneLegendOverlay(laidOut: laidOut, viewport: geo.size)
                        .allowsHitTesting(false)

                    VStack {
                        Spacer()

                        HStack {
                            Spacer()
                            zoomChrome(laidOut: laidOut)
                        }
                        .padding(.trailing, 14)
                        .padding(.bottom, 14)
                    }
                } else {
                    ContentUnavailableView {
                        Label("没有节点", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    } description: {
                        Text("选择系列或刷新目录。拖动画布平移，鼠标滚轮缩放。")
                    }
                }
            }
            .onAppear {
                lastSeriesKey = seriesKey
                if pan == .zero {
                    pan = CGSize(width: GlassChrome.sidebarWidth + 36, height: 24)
                    panStart = pan
                }
                installScrollWheelMonitor()
            }
            .onDisappear {
                removeScrollWheelMonitor()
            }
            .onChange(of: seriesKey) { _, newKey in
                if newKey != lastSeriesKey {
                    lastSeriesKey = newKey
                    pan.width = GlassChrome.sidebarWidth + 36
                    panStart = pan
                }
            }
            .onChange(of: focusRequest) { _, request in
                guard let request,
                      let item = laidOut?.nodeFrames.first(where: { $0.node.id == request.nodeID })
                else { return }
                let sidebarEdge = GlassChrome.panelPadding + GlassChrome.sidebarWidth
                let targetX = sidebarEdge + max(180, (geo.size.width - sidebarEdge) * 0.46)
                let nextPanX = targetX - item.frame.midX * zoom
                withAnimation(.spring(response: 0.38, dampingFraction: 1.0)) {
                    pan.width = nextPanX
                }
                panStart = pan
                panStart.width = nextPanX
            }
        }
    }

    // MARK: - Scroll wheel zoom (AppKit monitor)

    private func installScrollWheelMonitor() {
        removeScrollWheelMonitor()
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard shouldZoomCanvas(for: event) else { return event }
            let dy = event.scrollingDeltaY
            guard abs(dy) > 0.1 else { return event }
            // Ignore mostly-horizontal trackpad pans
            if abs(event.scrollingDeltaX) > abs(dy) * 1.5 {
                return event
            }
            DispatchQueue.main.async {
                let factor = 1.0 + dy * 0.004
                let next = zoom * CGFloat(factor)
                zoom = min(maxZoom, max(minZoom, next))
                zoomAtGestureStart = zoom
            }
            return nil // consume so the view doesn't also scroll oddly
        }
    }

    private func shouldZoomCanvas(for event: NSEvent) -> Bool {
        guard let window = event.window else { return false }
        let sidebarBoundary = sidebarCollapsed
            ? GlassChrome.panelPadding + 48
            : GlassChrome.sidebarWidth + GlassChrome.panelPadding * 2
        guard event.locationInWindow.x > sidebarBoundary else { return false }

        guard let contentView = window.contentView else { return true }
        let contentPoint = contentView.convert(event.locationInWindow, from: nil)
        var hitView = contentView.hitTest(contentPoint)
        while let view = hitView {
            if view is NSScrollView { return false }
            hitView = view.superview
        }
        return true
    }

    private func removeScrollWheelMonitor() {
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
    }

    // MARK: - World

    private func timelineWorld(_ laidOut: RoadmapLaidOutSeries, viewport: CGSize) -> some View {
        let m = laidOut.metrics
        let worldW = max(laidOut.contentSize.width, viewport.width / max(zoom, 0.01))
        let worldH = max(laidOut.contentSize.height, viewport.height / max(zoom, 0.01))

        return ZStack(alignment: .topLeading) {
            ForEach(RoadmapLane.allCases) { lane in
                let y = m.topPadding + m.timeAxisHeight + CGFloat(lane.rawValue) * m.laneHeight
                Rectangle()
                    .fill(lane.tint.opacity(colorScheme == .dark ? 0.08 : 0.06))
                    .frame(width: worldW, height: m.laneHeight)
                    .offset(x: 0, y: y)
            }

            ForEach(RoadmapLane.allCases) { lane in
                let y = m.topPadding + m.timeAxisHeight + CGFloat(lane.rawValue + 1) * m.laneHeight
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: worldW, y: y))
                }
                .stroke(Color.primary.opacity(0.07), lineWidth: 1)
            }

            edgesLayer(laidOut)
            timeAxis(laidOut)
            nodesLayer(laidOut)
        }
        .frame(width: worldW, height: worldH, alignment: .topLeading)
    }

    private func timeAxis(_ laidOut: RoadmapLaidOutSeries) -> some View {
        ForEach(Array(laidOut.dateTicks.enumerated()), id: \.offset) { _, tick in
            VStack(spacing: 1) {
                Text(axisLabel(tick.date))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                Rectangle()
                    .fill(Color.primary.opacity(0.2))
                    .frame(width: 1, height: 8)
            }
            .position(
                x: tick.x + laidOut.metrics.cardWidth / 2,
                y: laidOut.metrics.topPadding + 12
            )
        }
    }

    private func edgesLayer(_ laidOut: RoadmapLaidOutSeries) -> some View {
        Canvas { context, _ in
            for edge in laidOut.edgePaths {
                var path = Path()
                path.move(to: edge.start)
                for p in edge.via {
                    path.addLine(to: p)
                }
                path.addLine(to: edge.end)

                let color: Color =
                    edge.edge.kind == .branch
                    ? Color.primary.opacity(0.42)
                    : Color.primary.opacity(0.34)
                context.stroke(
                    path,
                    with: .color(color),
                    style: StrokeStyle(
                        lineWidth: edge.edge.kind == .branch ? 1.4 : 1.25,
                        lineCap: .square,
                        lineJoin: .miter
                    )
                )

                let previous = edge.via.last ?? edge.start
                context.stroke(
                    arrowHead(from: previous, to: edge.end),
                    with: .color(color),
                    style: StrokeStyle(lineWidth: 1.25, lineCap: .square, lineJoin: .miter)
                )
            }
        }
        .frame(width: laidOut.contentSize.width, height: laidOut.contentSize.height)
        .allowsHitTesting(false)
    }

    private func nodesLayer(_ laidOut: RoadmapLaidOutSeries) -> some View {
        ForEach(laidOut.nodeFrames) { item in
            let selected = focusedNodeID == item.node.id
            Button {
                onSelectNode(item.node)
            } label: {
                RoadmapNodeCard(node: item.node, isSelected: selected)
            }
            .buttonStyle(.plain)
            .frame(width: item.frame.width, height: item.frame.height)
            .position(x: item.frame.midX, y: item.frame.midY)
            .zIndex(selected ? 2 : 0)
        }
    }

    // MARK: - Gestures

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                isPanning = true
                pan = CGSize(
                    width: panStart.width + value.translation.width,
                    height: panStart.height + value.translation.height
                )
            }
            .onEnded { _ in
                panStart = pan
                isPanning = false
            }
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let next = zoomAtGestureStart * value.magnification
                zoom = min(maxZoom, max(minZoom, next))
            }
            .onEnded { _ in
                zoomAtGestureStart = zoom
            }
    }

    // MARK: - Chrome

    private var canvasBackground: some View {
        Color(nsColor: .windowBackgroundColor)
    }

    private func zoomChrome(laidOut: RoadmapLaidOutSeries) -> some View {
        // Bottom-right corner; scroll-wheel zooms.
        HStack(spacing: 10) {
            Image(systemName: "hand.draw.fill")
                .foregroundStyle(.secondary)
            Text(isPanning ? "拖动中" : "拖动 · 滚轮缩放")
                .font(.subheadline.weight(.medium))

            Text("\(Int(zoom * 100))%")
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(minWidth: 40)

            Button("复位") {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
                    zoom = 1
                    zoomAtGestureStart = 1
                    pan = CGSize(width: GlassChrome.sidebarWidth + 36, height: 24)
                    panStart = pan
                }
            }
            .buttonStyle(.glassProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .liquidGlassSurface(cornerRadius: 16, interactive: true)
        .zIndex(50)
    }

    private func laneLegendOverlay(laidOut: RoadmapLaidOutSeries, viewport: CGSize) -> some View {
        let m = laidOut.metrics
        return ZStack(alignment: .topLeading) {
            ForEach(RoadmapLane.allCases) { lane in
                let worldY = m.laneCenterY(lane)
                let screenY = worldY * zoom + pan.height
                HStack(spacing: 8) {
                    Capsule().fill(lane.tint).frame(width: 3, height: 20)
                    Text(lane.displayName)
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .liquidGlassSurface(cornerRadius: 10)
                .position(x: GlassChrome.sidebarWidth + 88, y: screenY)
                .opacity(screenY > 50 && screenY < viewport.height - 24 ? 1 : 0)
            }
        }
        .frame(width: viewport.width, height: viewport.height)
    }

    private func axisLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy/M/d"
        return f.string(from: date)
    }

    private func arrowHead(from start: CGPoint, to end: CGPoint) -> Path {
        let angle = atan2(end.y - start.y, end.x - start.x)
        let length: CGFloat = 5
        let spread: CGFloat = .pi / 6
        var path = Path()
        path.move(to: end)
        path.addLine(
            to: CGPoint(
                x: end.x - length * cos(angle - spread),
                y: end.y - length * sin(angle - spread)
            )
        )
        path.move(to: end)
        path.addLine(
            to: CGPoint(
                x: end.x - length * cos(angle + spread),
                y: end.y - length * sin(angle + spread)
            )
        )
        return path
    }
}

// MARK: - Card

private struct RoadmapNodeCard: View {
    let node: RoadmapNode
    let isSelected: Bool

    private let selectionColor = Color(nsColor: .systemPink)

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(node.version)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.58)
            Text(node.build)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .liquidGlassSurface(
            cornerRadius: 8,
            interactive: true
        )
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? selectionColor.opacity(0.30) : Color.clear)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isSelected ? selectionColor : Color.clear,
                    lineWidth: 2
                )
        }
        .overlay(alignment: .topTrailing) {
            if node.isCurrent {
                Circle().fill(.green).frame(width: 7, height: 7).padding(6)
            } else if node.isVirtualPublic {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(.orange)
                    .padding(5)
            }
        }
        .shadow(
            color: isSelected ? selectionColor.opacity(0.35) : .clear,
            radius: isSelected ? 9 : 0,
            y: 2
        )
        .scaleEffect(isSelected ? 1.055 : 1)
        .animation(nil, value: isSelected)
    }

}

// MARK: - Floating detail

struct FloatingDetailPanel: View {
    let release: FirmwareRelease
    let roadmapNode: RoadmapNode?
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(release.osStr)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(roadmapNode?.version ?? release.version)
                        .font(.headline)
                        .lineLimit(2)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .help("关闭详情")
                .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider().opacity(0.3)

            ReleaseDetailView(release: release, roadmapNode: roadmapNode)
                .frame(maxHeight: 520)
        }
        .frame(width: 400)
        .liquidGlassSurface(cornerRadius: 20, interactive: true)
    }
}
