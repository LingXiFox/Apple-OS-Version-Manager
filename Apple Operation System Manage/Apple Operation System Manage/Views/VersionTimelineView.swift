//
//  VersionTimelineView.swift
//  Apple Operation System Manage
//

import SwiftData
import SwiftUI

/// Vertical timeline with channel-colored nodes (info-display focus).
struct VersionTimelineView: View {
    @Binding var selection: String?
    let platforms: Set<String>
    let channels: Set<String>
    let searchText: String

    @Query(sort: [
        SortDescriptor(\FirmwareRelease.releasedAt, order: .reverse),
        SortDescriptor(\FirmwareRelease.version, order: .reverse),
    ])
    private var allReleases: [FirmwareRelease]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var filtered: [FirmwareRelease] {
        allReleases.filter { release in
            if !platforms.isEmpty && !platforms.contains(release.osStr) { return false }
            if !channels.isEmpty && !channels.contains(release.channelRaw) { return false }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let hay =
                    "\(release.version) \(release.build) \(release.uniqueBuild ?? "") \(release.osStr)"
                    .lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }
    }

    private var sections: [(key: String, items: [FirmwareRelease])] {
        var map: [String: [FirmwareRelease]] = [:]
        var order: [String] = []
        for release in filtered {
            let key: String = {
                if let date = release.releasedAt {
                    return Formatters.yearMonthLabel(date)
                }
                return "日期未知"
            }()
            if map[key] == nil {
                order.append(key)
                map[key] = []
            }
            map[key, default: []].append(release)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    var body: some View {
        Group {
            if filtered.isEmpty {
                ContentUnavailableView {
                    Label(
                        allReleases.isEmpty ? "还没有数据" : "无匹配结果",
                        systemImage: allReleases.isEmpty
                            ? "arrow.triangle.2.circlepath" : "line.3.horizontal.decrease.circle"
                    )
                } description: {
                    Text(
                        allReleases.isEmpty
                            ? "点击工具栏「刷新目录」拉取并增强版本信息。"
                            : "试试调整平台、通道或搜索词。"
                    )
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(sections.enumerated()), id: \.element.key) { _, section in
                                sectionHeader(section.key)
                                    .id("section-\(section.key)")

                                ForEach(Array(section.items.enumerated()), id: \.element.id) {
                                    index,
                                    release in
                                    TimelineNodeRow(
                                        release: release,
                                        isSelected: selection == release.id,
                                        isFirst: index == 0,
                                        isLast: index == section.items.count - 1
                                    )
                                    .id(release.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 1.0)) {
                                            selection = release.id
                                        }
                                    }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityAddTraits(selection == release.id ? .isSelected : [])
                                    .accessibilityAction {
                                        selection = release.id
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 8)
                        .padding(.trailing, 12)
                    }
                    .onChange(of: selection) { _, newValue in
                        guard let newValue else { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 36)
            .padding(.top, 16)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background)
    }
}

// MARK: - Node row

private struct TimelineNodeRow: View {
    let release: FirmwareRelease
    let isSelected: Bool
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            timelineRail

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(release.version)
                        .font(.body.weight(isSelected ? .semibold : .medium))
                        .lineLimit(1)
                    ChannelBadge(channel: release.channel)
                    if release.isCurrent {
                        Text("当前")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.green.opacity(0.15), in: Capsule())
                            .foregroundStyle(.green)
                    }
                }

                HStack(spacing: 6) {
                    Text(release.osStr)
                    Text("·")
                    Text(release.displayBuild)
                        .font(.caption.monospaced())
                    Text("·")
                    Text(Formatters.releaseDate(release.releasedAt))
                    if let size = release.primaryDisplayAsset?.sizeBytes {
                        Text("·")
                        Text(Formatters.byteCount(size))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.accentColor.opacity(0.1))
                }
            }
        }
        .padding(.leading, 8)
    }

    private var timelineRail: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(isFirst ? Color.clear : Color.secondary.opacity(0.25))
                .frame(width: 2, height: 10)

            ZStack {
                if release.channel == .bsi {
                    Circle()
                        .strokeBorder(release.channel.tint, lineWidth: 2)
                        .frame(width: 12, height: 12)
                        .background(Circle().fill(Color(.windowBackgroundColor)))
                } else {
                    Circle()
                        .fill(release.channel.tint)
                        .frame(width: 10, height: 10)
                        .overlay {
                            if isSelected {
                                Circle()
                                    .strokeBorder(release.channel.tint.opacity(0.4), lineWidth: 3)
                                    .frame(width: 16, height: 16)
                            }
                        }
                }
            }
            .frame(height: 16)

            Rectangle()
                .fill(isLast ? Color.clear : Color.secondary.opacity(0.25))
                .frame(width: 2)
                .frame(maxHeight: .infinity)
        }
        .frame(width: 20)
    }
}
