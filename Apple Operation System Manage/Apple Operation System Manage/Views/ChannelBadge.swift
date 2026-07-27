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
