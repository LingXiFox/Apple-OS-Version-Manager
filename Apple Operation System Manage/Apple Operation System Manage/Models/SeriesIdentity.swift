//
//  SeriesIdentity.swift
//  Apple Operation System Manage
//

import Foundation
import SwiftUI

/// Marketing major series, e.g. iOS 26 → major 26, key "iOS/26".
enum SeriesIdentity {
    /// Extract marketing major from AppleDB-style version strings.
    static func major(from version: String) -> Int? {
        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Prefer "26.5.2", "26.0 beta 4", "26.3.1 (a)"
        if let match = firstMatch(in: trimmed, pattern: #"(\d{1,2})\.\d+"#),
           let value = Int(match),
           (1 ... 99).contains(value)
        {
            return value
        }

        // Fallback: first standalone 1–2 digit token that isn't a lone year-like 20xx
        if let match = firstMatch(in: trimmed, pattern: #"\b(\d{1,2})\b"#),
           let value = Int(match),
           (1 ... 99).contains(value)
        {
            return value
        }
        return nil
    }

    static func seriesKey(osStr: String, major: Int) -> String {
        "\(osStr)/\(major)"
    }

    static func seriesKey(osStr: String, version: String) -> String? {
        guard let major = major(from: version) else { return nil }
        return seriesKey(osStr: osStr, major: major)
    }

    static func displayTitle(osStr: String, major: Int) -> String {
        "\(osStr) \(major)"
    }

    static func parseKey(_ key: String) -> (osStr: String, major: Int)? {
        let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2, let major = Int(parts[1]) else { return nil }
        return (parts[0], major)
    }

    private static func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges >= 2,
              let r = Range(match.range(at: 1), in: text)
        else { return nil }
        return String(text[r])
    }
}

/// Vertical lanes inside one series roadmap (matches product reference).
enum RoadmapLane: Int, CaseIterable, Identifiable, Sendable, Comparable {
    case devBeta = 0
    case publicBeta = 1
    case release = 2
    case security = 3

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .devBeta: return "开发者测试版"
        case .publicBeta: return "公测版"
        case .release: return "正式版"
        case .security: return "后台安全补丁"
        }
    }

    var tint: Color {
        switch self {
        case .devBeta: return .orange
        case .publicBeta: return Color.orange.opacity(0.85)
        case .release: return .accentColor
        case .security: return .teal
        }
    }

    static func < (lhs: RoadmapLane, rhs: RoadmapLane) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Map release channel → lane.
    /// - Parameter forcePublic: when true (RSS hit / explicit), prefer public lane for betas.
    static func from(
        channel: ReleaseChannel,
        version: String,
        forcePublic: Bool = false
    ) -> RoadmapLane? {
        let lower = version.lowercased()
        let looksPublic =
            forcePublic
            || lower.contains("public beta")
            || lower.contains("publicbeta")
            || lower.contains("公测")

        switch channel {
        case .publicBeta:
            return .publicBeta
        case .beta:
            return looksPublic ? .publicBeta : .devBeta
        case .rc, .release:
            return .release
        case .bsi, .rsr:
            return .security
        case .internalBuild, .unknown:
            return nil
        }
    }
}
