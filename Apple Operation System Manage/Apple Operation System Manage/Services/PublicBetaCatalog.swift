//
//  PublicBetaCatalog.swift
//  Apple Operation System Manage
//

import Foundation

nonisolated struct PublicBetaRecord: Sendable, Hashable {
    let osStr: String
    let version: String
    let betaNumber: Int
    let build: String
    let releasedAt: Date?
    let title: String
    let source: String

    var displayVersion: String {
        "\(version) Public Beta \(betaNumber)"
    }

    var key: String {
        Self.key(osStr: osStr, build: build)
    }

    static func key(osStr: String, build: String) -> String {
        "\(osStr)|\(normalizeBuild(build))"
    }

    static func normalizeBuild(_ build: String) -> String {
        var normalized = build.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in ["-RC", "-RC-sim", "-sim", "-SDK", "-GM", "-pulled"] {
            if normalized.hasSuffix(suffix) {
                normalized = String(normalized.dropLast(suffix.count))
            }
        }
        return normalized
    }

    static func parseDay(_ raw: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: raw)
    }
}

nonisolated struct PublicBetaSnapshot: Sendable {
    static let empty = PublicBetaSnapshot(records: [])

    private let recordsByKey: [String: PublicBetaRecord]

    init(records: [PublicBetaRecord]) {
        var mapped: [String: PublicBetaRecord] = [:]
        for record in records {
            mapped[record.key] = record
        }
        recordsByKey = mapped
    }

    var count: Int { recordsByKey.count }

    func record(osStr: String, build: String) -> PublicBetaRecord? {
        recordsByKey[PublicBetaRecord.key(osStr: osStr, build: build)]
    }
}

nonisolated private struct PublicBetaSeedFile: Decodable {
    let records: [PublicBetaSeedEntry]
}

nonisolated private struct PublicBetaSeedEntry: Decodable {
    let platforms: [String]
    let version: String
    let beta: Int
    let build: String
    let released: String
    let source: String

    func expanded() -> [PublicBetaRecord] {
        platforms.map { platform in
            PublicBetaRecord(
                osStr: platform,
                version: version,
                betaNumber: beta,
                build: build,
                releasedAt: PublicBetaRecord.parseDay(released),
                title: "\(platform) \(version) Public Beta \(beta) (\(build))",
                source: source
            )
        }
    }
}

@MainActor
final class PublicBetaIndex {
    static let shared = PublicBetaIndex()

    private var seedRecords: [String: PublicBetaRecord] = [:]
    private var liveRecords: [String: PublicBetaRecord] = [:]
    private var seedLoaded = false

    private(set) var lastFetchAt: Date?
    private(set) var lastHitCount = 0
    private(set) var lastSources: [String] = []

    init() {
        loadSeedIfNeeded()
    }

    var recordCount: Int {
        combinedRecords().count
    }

    func snapshot() -> PublicBetaSnapshot {
        loadSeedIfNeeded()
        return PublicBetaSnapshot(records: Array(combinedRecords().values))
    }

    func replaceLive(records: [PublicBetaRecord]) {
        loadSeedIfNeeded()
        liveRecords = Self.index(records)
        lastFetchAt = .now
        lastHitCount = liveRecords.count
        lastSources = Array(Set(liveRecords.values.map(\.source))).sorted()
    }

    func record(osStr: String, build: String) -> PublicBetaRecord? {
        loadSeedIfNeeded()
        let key = PublicBetaRecord.key(osStr: osStr, build: build)
        return liveRecords[key] ?? seedRecords[key]
    }

    private func loadSeedIfNeeded() {
        guard !seedLoaded else { return }
        seedLoaded = true
        guard let url = Bundle.main.url(forResource: "public_beta_builds", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let seed = try? JSONDecoder().decode(PublicBetaSeedFile.self, from: data)
        else { return }
        seedRecords = Self.index(seed.records.flatMap { $0.expanded() })
    }

    private func combinedRecords() -> [String: PublicBetaRecord] {
        seedRecords.merging(liveRecords) { seed, live in
            if live.betaNumber > 0, live.releasedAt != nil { return live }
            return seed
        }
    }

    private static func index(_ records: [PublicBetaRecord]) -> [String: PublicBetaRecord] {
        var result: [String: PublicBetaRecord] = [:]
        for record in records {
            guard !record.osStr.isEmpty,
                  !record.version.isEmpty,
                  record.betaNumber > 0,
                  !record.build.isEmpty
            else { continue }
            result[record.key] = record
        }
        return result
    }
}
