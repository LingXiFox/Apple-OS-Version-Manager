//
//  ReleaseListView.swift
//  Apple Operation System Manage
//

import SwiftData
import SwiftUI

struct ReleaseListView: View {
    @Binding var selection: String?
    let platforms: Set<String>
    let channels: Set<String>
    let searchText: String

    @Query(sort: [
        SortDescriptor(\FirmwareRelease.releasedAt, order: .reverse),
        SortDescriptor(\FirmwareRelease.version, order: .reverse),
    ])
    private var allReleases: [FirmwareRelease]

    private var filtered: [FirmwareRelease] {
        allReleases.filter { release in
            if !platforms.isEmpty && !platforms.contains(release.osStr) {
                return false
            }
            if !channels.isEmpty && !channels.contains(release.channelRaw) {
                return false
            }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let hay = "\(release.version) \(release.build) \(release.uniqueBuild ?? "") \(release.osStr)"
                    .lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }
    }

    var body: some View {
        List(selection: $selection) {
            if filtered.isEmpty {
                ContentUnavailableView {
                    Label(
                        allReleases.isEmpty ? "还没有数据" : "无匹配结果",
                        systemImage: allReleases.isEmpty ? "arrow.triangle.2.circlepath" : "line.3.horizontal.decrease.circle"
                    )
                } description: {
                    Text(
                        allReleases.isEmpty
                            ? "点击工具栏「刷新目录」从 AppleDB 拉取 iOS / iPadOS / macOS 版本信息。"
                            : "试试调整平台、通道或搜索词。"
                    )
                }
            } else {
                ForEach(filtered) { release in
                    ReleaseRowView(release: release)
                        .tag(release.id)
                        .accessibilityLabel(accessibilityLabel(for: release))
                }
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
    }

    private func accessibilityLabel(for release: FirmwareRelease) -> String {
        let date = Formatters.releaseDate(release.releasedAt)
        return "\(release.osStr) \(release.version)，\(release.channel.displayName)，Build \(release.displayBuild)，\(date)"
    }
}

struct ReleaseRowView: View {
    let release: FirmwareRelease

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Circle()
                .fill(release.channel.tint)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(release.version)
                        .font(.body.weight(.medium))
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

                HStack(spacing: 8) {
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

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}
