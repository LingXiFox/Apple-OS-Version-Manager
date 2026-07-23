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
    @Binding var selection: String?
    var seriesKey: String?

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
                backgroundGradient.ignoresSafeArea()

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

                    // Stats top-trailing; zoom chrome bottom-trailing (user request).
                    VStack {
                        HStack {
                            Spacer()
                            Text("\(laidOut.graph.nodes.count) 节点 · 公测 \(laidOut.graph.nodes.filter { $0.lane == .publicBeta }.count)")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background { GlassChrome.chromeBackground(cornerRadius: 12) }
                        }
                        .padding(.top, 10)
                        .padding(.trailing, 14)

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
                    zoom = 1
                    zoomAtGestureStart = 1
                    pan = CGSize(width: GlassChrome.sidebarWidth + 36, height: 24)
                    panStart = pan
                }
            }
        }
    }

    // MARK: - Scroll wheel zoom (AppKit monitor)

    private func installScrollWheelMonitor() {
        removeScrollWheelMonitor()
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            // Only zoom when our app is active and option/ctrl held OR pure vertical over window.
            // Always treat vertical scroll as zoom on the canvas (product request).
            let dy = event.scrollingDeltaY
            guard abs(dy) > 0.1 else { return event }
            // Ignore mostly-horizontal trackpad pans
            if abs(event.scrollingDeltaX) > abs(dy) * 1.5 {
                return event
            }
            DispatchQueue.main.async {
                let factor = 1.0 + dy * 0.012
                let next = zoom * CGFloat(factor)
                zoom = min(maxZoom, max(minZoom, next))
                zoomAtGestureStart = zoom
            }
            return nil // consume so the view doesn't also scroll oddly
        }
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
                    ? Color.cyan.opacity(0.5)
                    : Color.primary.opacity(0.32)
                context.stroke(
                    path,
                    with: .color(color),
                    style: StrokeStyle(
                        lineWidth: edge.edge.kind == .branch ? 1.5 : 1.35,
                        lineCap: .square,
                        lineJoin: .miter,
                        dash: edge.edge.kind == .branch ? [4, 3] : []
                    )
                )
            }
        }
        .frame(width: laidOut.contentSize.width, height: laidOut.contentSize.height)
        .allowsHitTesting(false)
    }

    private func nodesLayer(_ laidOut: RoadmapLaidOutSeries) -> some View {
        ForEach(laidOut.nodeFrames) { item in
            let selected = selection == item.node.releaseID
            Button {
                selection = item.node.releaseID
            } label: {
                RoadmapNodeCard(node: item.node, isSelected: selected)
            }
            .buttonStyle(.plain)
            .frame(width: item.frame.width, height: item.frame.height)
            .position(x: item.frame.midX, y: item.frame.midY)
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

    private var backgroundGradient: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color(red: 0.07, green: 0.08, blue: 0.11), Color(red: 0.04, green: 0.05, blue: 0.07)]
                : [Color(red: 0.93, green: 0.94, blue: 0.96), Color(red: 0.88, green: 0.90, blue: 0.93)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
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
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background { GlassChrome.chromeBackground(cornerRadius: 16) }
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
                .background { GlassChrome.chromeBackground(cornerRadius: 10) }
                .position(x: GlassChrome.sidebarWidth + 88, y: screenY)
                .opacity(screenY > 50 && screenY < viewport.height - 24 ? 1 : 0)
            }
        }
        .frame(width: viewport.width, height: viewport.height)
    }

    private func axisLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f.string(from: date)
    }
}

// MARK: - Card

private struct RoadmapNodeCard: View {
    let node: RoadmapNode
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(short(node.version))
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(node.build)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.regularMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.accentColor : node.lane.tint.opacity(0.55),
                            lineWidth: isSelected ? 2 : 1
                        )
                }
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
        .shadow(color: .black.opacity(isSelected ? 0.25 : 0.12), radius: isSelected ? 10 : 4, y: 2)
        .scaleEffect(isSelected ? 1.04 : 1)
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: isSelected)
    }

    private func short(_ s: String) -> String {
        s.count > 18 ? String(s.prefix(16)) + "…" : s
    }
}

// MARK: - Floating detail

struct FloatingDetailPanel: View {
    let release: FirmwareRelease
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(release.osStr)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(release.version)
                        .font(.headline)
                        .lineLimit(2)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider().opacity(0.3)

            ReleaseDetailView(release: release)
                .frame(maxHeight: 520)
        }
        .frame(width: 400)
        .background { GlassChrome.chromeBackground(cornerRadius: 20) }
    }
}
