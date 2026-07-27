//
//  Formatters.swift
//  Apple Operation System Manage
//

import Foundation

nonisolated enum Formatters {
    static let day: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    static let dayTime: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func byteCount(_ bytes: Int64?) -> String {
        guard let bytes else { return "—" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func releaseDate(_ date: Date?) -> String {
        guard let date else { return "日期未知" }
        if hasClockTime(date) {
            return dayTime.string(from: date)
        }
        return day.string(from: date)
    }

    /// True when the timestamp carries a non-midnight clock component (UTC).
    static func hasClockTime(_ date: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? TimeZone.current
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return (parts.hour ?? 0) != 0 || (parts.minute ?? 0) != 0 || (parts.second ?? 0) != 0
    }

    static func parseISO8601(_ raw: String) -> Date? {
        isoFractional.date(from: raw) ?? iso.date(from: raw)
    }

    /// Shared `yyyy-MM-dd` (UTC, POSIX) parser used by ingest / seed / RSS paths.
    /// DateFormatter is documented thread-safe on modern macOS.
    private static let utcDay: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Parses a leading `yyyy-MM-dd` day stamp (ignores anything after the date).
    static func parseUTCDay(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        return utcDay.date(from: String(raw.prefix(10)))
    }

    /// Canvas time-axis tick label.
    static let axisDay: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/M/d"
        return f
    }()
}

/// Shared HTTP constants for all outbound catalog clients.
nonisolated enum AppHTTP {
    static let userAgent = "AppleOSVersionManager/1.0 (macOS; info-display)"
}
