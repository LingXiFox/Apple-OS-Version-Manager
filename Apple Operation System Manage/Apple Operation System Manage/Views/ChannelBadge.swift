//
//  ChannelBadge.swift
//  Apple Operation System Manage
//

import SwiftUI

struct ChannelBadge: View {
    let channel: ReleaseChannel

    var body: some View {
        Text(channel.displayName)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(channel.tint)
            .background(channel.tint.opacity(0.15), in: Capsule())
            .accessibilityLabel(channel.displayName)
    }
}

struct SignedBadge: View {
    let status: SignedStatus
    let deviceCount: Int

    var body: some View {
        let text: String = {
            switch status {
            case .signed:
                return deviceCount > 0 ? "已签名 · \(deviceCount) 设备" : "已签名"
            case .unsigned:
                return "未签名"
            case .unknown:
                return "签名未知"
            }
        }()

        Text(text)
            .font(.caption2)
            .foregroundStyle(.secondary)
    }
}
