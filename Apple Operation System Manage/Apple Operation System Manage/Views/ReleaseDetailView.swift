//
//  ReleaseDetailView.swift
//  Apple Operation System Manage
//

import SwiftUI

struct ReleaseDetailView: View {
    let release: FirmwareRelease
    var roadmapNode: RoadmapNode? = nil
    @Environment(\.openURL) private var openURL

    private var displayVersion: String {
        roadmapNode?.version ?? release.version
    }

    private var displayBuild: String {
        roadmapNode?.build ?? release.displayBuild
    }

    private var displayChannel: ReleaseChannel {
        roadmapNode?.channel ?? release.channel
    }

    private var displayReleasedAt: Date? {
        roadmapNode?.releasedAt ?? release.releasedAt
    }

    private var displayIsCurrent: Bool {
        roadmapNode?.isCurrent ?? release.isCurrent
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                metaGrid
                assetsSection
                linksSection
                footer
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(24)
        }
        .navigationTitle(displayVersion)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(release.osStr)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                ChannelBadge(channel: displayChannel)
                if displayIsCurrent {
                    Text("当前可用")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.green.opacity(0.15), in: Capsule())
                        .foregroundStyle(.green)
                }
            }

            Text(displayVersion)
                .font(.largeTitle.weight(.semibold))
                .textSelection(.enabled)

            HStack(spacing: 12) {
                labeled("Build", displayBuild)
                if let unique = release.uniqueBuild, unique != release.build {
                    labeled("Unique", unique)
                }
            }
            .font(.body.monospaced())
        }
    }

    private var metaGrid: some View {
        GroupBox("信息") {
            VStack(alignment: .leading, spacing: 10) {
                row("发布日期", Formatters.releaseDate(displayReleasedAt))
                if displayIsCurrent {
                    row("可用性", "GDMF 当前公开可用")
                }
                row(
                    "签名",
                    {
                        switch release.signedStatus {
                        case .signed:
                            return release.signedDeviceCount > 0
                                ? "已签名（\(release.signedDeviceCount) 台设备）"
                                : "已签名"
                        case .unsigned: return "未签名"
                        case .unknown: return "未知"
                        }
                    }()
                )
                row("设备映射", "\(release.deviceMapCount) 个标识符")
                row("数据来源", release.sourceTag)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
    }

    private var assetsSection: some View {
        GroupBox("发布包") {
            if release.assets.isEmpty {
                Text("暂无资产链接（部分 Internal/历史条目无 sources）")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    if release.channel == .bsi {
                        Label(
                            "后台安全改进通常为小型 OTA，而非完整 IPSW 还原包",
                            systemImage: "shield.lefthalf.filled"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    ForEach(Array(release.assets.enumerated()), id: \.offset) { _, asset in
                        assetRow(asset)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func assetRow(_ asset: FirmwareAsset) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(asset.assetType.rawValue.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(Formatters.byteCount(asset.sizeBytes))
                    .font(.title3.monospacedDigit())
                if asset.deviceCount > 0 {
                    Text("\(asset.deviceCount) 设备变体")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if asset.hasDecryptionKey {
                    Text("含系统解密材料（不在应用内展示密钥）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if let url = asset.url {
                Button {
                    openURL(url)
                } label: {
                    Label(
                        asset.assetType == .ipsw ? "在浏览器打开 IPSW" : "在浏览器打开",
                        systemImage: "safari"
                    )
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }

    private var linksSection: some View {
        GroupBox("说明文档") {
            VStack(alignment: .leading, spacing: 8) {
                linkButton(title: "发行说明", url: release.releaseNotesURL)
                linkButton(title: "安全更新说明", url: release.securityNotesURL)
                if release.releaseNotesURL == nil && release.securityNotesURL == nil {
                    Text("暂无官方说明链接")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
    }

    private var footer: some View {
        Text("非 Apple 官方产品。数据聚合自 AppleDB · ipsw.me · Apple GDMF；固件深链至 Apple CDN，不托管二进制。签名与「当前可用」有时效，请以官方为准。")
            .font(.caption2)
            .foregroundStyle(.tertiary)
    }

    private func linkButton(title: String, url: URL?) -> some View {
        Group {
            if let url {
                Button {
                    openURL(url)
                } label: {
                    Label(title, systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.link)
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .leading)
            Text(value)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(.body)
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .foregroundStyle(.secondary)
                .font(.caption)
            Text(value)
                .textSelection(.enabled)
        }
    }
}

struct ReleaseDetailEmptyView: View {
    var body: some View {
        ContentUnavailableView {
            Label("选择一个版本", systemImage: "clock.arrow.circlepath")
        } description: {
            Text("在左侧时间列表中点选版本，查看发布时间、包大小与 IPSW 外链。")
        }
    }
}
