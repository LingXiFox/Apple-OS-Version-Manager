//
//  RoadmapSidebarContent.swift
//  Apple Operation System Manage
//

import SwiftUI

struct RoadmapSidebarContent: View {
    let platforms: [String]
    @Binding var selectedPlatform: String
    let series: [RoadmapSeriesInfo]
    let selectedSeriesKey: String?
    let nodes: [RoadmapNode]
    let focusedNodeID: String?
    @Binding var searchText: String
    @Binding var showSDKSimulator: Bool
    let localCount: Int
    let currentCount: Int
    let snapshotMessage: String?
    let onSelectSeries: (String) -> Void
    let onSelectNode: (RoadmapNode) -> Void

    /// Lane filter for the node directory (nil = all lanes).
    @State private var laneFilter: RoadmapLane?

    private let platformColumns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
    ]

    private var selectedSeriesTitle: String {
        series.first(where: { $0.key == selectedSeriesKey })?.title ?? "选择大版本"
    }

    private var filteredNodes: [RoadmapNode] {
        var result = nodes
        if let laneFilter {
            result = result.filter { $0.lane == laneFilter }
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return result }
        return result.filter {
            $0.version.localizedCaseInsensitiveContains(query)
                || $0.build.localizedCaseInsensitiveContains(query)
                || $0.lane.displayName.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            platformSection
            seriesSection

            Toggle("显示 SDK / 模拟器", isOn: $showSDKSimulator)
                .controlSize(.small)
                .toggleStyle(.switch)

            searchField
            Divider().opacity(0.3)
            nodeDirectory
            Divider().opacity(0.3)
            catalogSummary
        }
        .padding(14)
    }

    private var platformSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("平台")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: platformColumns, spacing: 6) {
                ForEach(platforms, id: \.self) { key in
                    let selected = selectedPlatform == key
                    Button {
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            selectedPlatform = key
                        }
                    } label: {
                        Text(platformLabel(key))
                            .font(.caption2.weight(selected ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(
                        GlassButtonStyle(
                            selected
                                ? .regular.tint(Color.accentColor.opacity(0.32))
                                : .regular
                        )
                    )
                    .controlSize(.small)
                }
            }
        }
    }

    private var seriesSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("大版本")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            Menu {
                ForEach(series) { item in
                    Button {
                        onSelectSeries(item.key)
                    } label: {
                        if item.key == selectedSeriesKey {
                            Label(item.title, systemImage: "checkmark")
                        } else {
                            Text("\(item.title) · \(item.nodeCount)")
                        }
                    }
                }
            } label: {
                HStack {
                    Text(selectedSeriesTitle)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Text("\(nodes.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
                .frame(maxWidth: .infinity)
            }
            .menuStyle(.button)
            .buttonStyle(.glass)
            .disabled(series.isEmpty)
        }
    }

    private var searchField: some View {
        TextField("版本号或 Build", text: $searchText)
            .textFieldStyle(.roundedBorder)
            .overlay(alignment: .trailing) {
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 5)
                }
            }
    }

    private var nodeDirectory: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("版本节点")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(filteredNodes.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }

            // Plain SwiftUI chips: an AppKit segmented control here forces the glass
            // layer to re-snapshot on every click (sidebar flicker + the rounded-border
            // text field momentarily rendering a black backdrop).
            HStack(spacing: 6) {
                laneFilterChip(nil, label: "全部")
                ForEach(RoadmapLane.allCases) { lane in
                    laneFilterChip(lane, label: laneFilterLabel(lane))
                }
            }

            if filteredNodes.isEmpty {
                Text(nodes.isEmpty ? "当前大版本没有节点" : "没有匹配项")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, 6)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredNodes) { node in
                            nodeRow(node)
                        }
                    }
                }
                .scrollIndicators(.automatic)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func nodeRow(_ node: RoadmapNode) -> some View {
        let selected = node.id == focusedNodeID
        return Button {
            onSelectNode(node)
        } label: {
            HStack(spacing: 8) {
                Capsule()
                    .fill(node.lane.tint)
                    .frame(width: 3, height: 24)

                VStack(alignment: .leading, spacing: 1) {
                    Text(node.version)
                        .font(.caption.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                    Text(node.build)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(node.lane.displayName)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                if node.isCurrent {
                    Circle()
                        .fill(.green)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.16) : Color.clear)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var catalogSummary: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                LabeledContent("本地", value: "\(localCount)")
                LabeledContent("当前", value: "\(currentCount)")
            }
            .font(.caption)

            if let snapshotMessage {
                Text(snapshotMessage)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
        }
    }

    private func laneFilterLabel(_ lane: RoadmapLane) -> String {
        switch lane {
        case .devBeta: return "Beta"
        case .release: return "正式"
        case .security: return "安全"
        }
    }

    private func laneFilterChip(_ lane: RoadmapLane?, label: String) -> some View {
        let selected = laneFilter == lane
        let tint = lane?.tint ?? Color.accentColor
        return Button {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                laneFilter = lane
            }
        } label: {
            Text(label)
                .font(.caption2.weight(selected ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
        }
        .buttonStyle(
            GlassButtonStyle(
                selected ? .regular.tint(tint.opacity(0.32)) : .regular
            )
        )
        .controlSize(.small)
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
}
