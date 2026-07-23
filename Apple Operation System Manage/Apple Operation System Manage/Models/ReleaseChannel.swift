//
//  ReleaseChannel.swift
//  Apple Operation System Manage
//

import Foundation
import SwiftUI

enum ReleaseChannel: String, CaseIterable, Identifiable, Codable, Sendable {
    case release
    case beta
    case publicBeta
    case rc
    case rsr
    case bsi
    case internalBuild = "internal"
    case unknown

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .release: return "正式版"
        case .beta: return "Beta"
        case .publicBeta: return "Public Beta"
        case .rc: return "RC"
        case .rsr: return "RSR"
        case .bsi: return "后台安全改进"
        case .internalBuild: return "Internal"
        case .unknown: return "未知"
        }
    }

    /// Channels shown in filters / default browsing.
    static var browseable: [ReleaseChannel] {
        [.release, .beta, .publicBeta, .rc, .rsr, .bsi]
    }

    var tint: Color {
        switch self {
        case .release: return .accentColor
        case .beta, .publicBeta: return .orange
        case .rc: return .purple
        case .rsr: return .pink
        case .bsi: return .teal
        case .internalBuild, .unknown: return .secondary
        }
    }

    /// Derive channel from AppleDB flags (priority: bsi > rsr > rc > beta > release).
    static func derive(
        beta: Bool,
        rc: Bool,
        rsr: Bool,
        bsi: Bool,
        isInternal: Bool,
        uniqueBuild: String?,
        key: String?
    ) -> ReleaseChannel {
        if isInternal { return .internalBuild }
        if bsi { return .bsi }
        if rsr { return .rsr }
        if rc
            || uniqueBuild?.localizedCaseInsensitiveContains("-RC") == true
            || key?.localizedCaseInsensitiveContains("-RC") == true
        {
            return .rc
        }
        if beta { return .beta }
        return .release
    }
}

enum OSPlatform: String, CaseIterable, Identifiable, Codable, Sendable {
    case iOS
    case iPadOS
    case macOS
    case watchOS
    case tvOS
    case visionOS
    case other

    var id: String { rawValue }

    var displayName: String { rawValue }

    /// AppleDB path segment for main dump (family slice).
    var appleDBMainPath: String? {
        switch self {
        case .iOS, .iPadOS: return "iOS" // dump includes iPadOS; filter by osStr
        case .macOS: return "macOS"
        case .watchOS: return "watchOS"
        case .tvOS: return "tvOS"
        case .visionOS: return "visionOS"
        case .other: return nil
        }
    }

    static func from(osStr: String) -> OSPlatform {
        switch osStr {
        case "iOS": return .iOS
        case "iPadOS": return .iPadOS
        case "macOS", "Mac OS X": return .macOS
        case "watchOS": return .watchOS
        case "tvOS": return .tvOS
        case "visionOS": return .visionOS
        default: return .other
        }
    }

    /// Platforms ingested in P1.
    static var phase1Targets: [OSPlatform] { [.iOS, .macOS] }
}

enum AssetType: String, Codable, Sendable {
    case ipsw
    case ota
    case installassistant
    case other
}

enum SignedStatus: String, Codable, Sendable {
    case unknown
    case unsigned
    case signed
}
