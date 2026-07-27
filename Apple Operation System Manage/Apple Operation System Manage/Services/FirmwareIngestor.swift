//
//  FirmwareIngestor.swift
//  Apple Operation System Manage
//

import Foundation
import SwiftData

struct IngestProgress: Sendable, Equatable {
    var phase: String
    var fraction: Double?
    var recordsImported: Int

    static let idle = IngestProgress(phase: "", fraction: nil, recordsImported: 0)
}

struct IngestReport: Sendable {
    var imported: Int
    var skipped: Int
    var byOS: [String: Int]
    var duration: TimeInterval
    var message: String
    var inserted: Int
    var updated: Int
    var removed: Int
    var unchangedSlices: Int
}

enum FirmwareIngestorError: Error, LocalizedError {
    case noTargets

    var errorDescription: String? {
        switch self {
        case .noTargets:
            return "No ingest targets configured"
        }
    }
}

/// Imports AppleDB dumps, then enriches with ipsw.me + GDMF (P1–P2).
@MainActor
final class FirmwareIngestor {
    private let client: AppleDBClient
    private let enricher: CatalogEnricher
    private let allowedOS: Set<String>

    init(
        client: AppleDBClient = .shared,
        allowedOS: Set<String> = [
            "iOS", "iPadOS",
            "macOS", "Mac OS X", "OS X",
            "watchOS", "tvOS", "visionOS",
            // HomePod / audio / accessory firmware names seen in AppleDB
            "audioOS", "HomePod Software", "AirPods Firmware", "Bluetooth Headset Firmware",
        ]
    ) {
        self.client = client
        self.enricher = CatalogEnricher()
        self.allowedOS = allowedOS
    }

    func ingestCatalog(
        modelContext: ModelContext,
        progress: @escaping @MainActor (IngestProgress) -> Void
    ) async throws -> IngestReport {
        let started = Date()
        var imported = 0
        var skipped = 0
        var byOS: [String: Int] = [:]
        var staged: [MappedRelease] = []
        staged.reserveCapacity(6_000)
        var changedSlices = Set<String>()
        var unchangedSlices = 0

        let existing = try modelContext.fetch(FetchDescriptor<FirmwareRelease>())

        // AppleDB OS slices (iOS dump includes iPadOS; audio lives under legacy names:
        // "HomePod Software" → audioOS, "AirPods/Bluetooth Headset Firmware" → AirPods).
        let slices: [(path: String, label: String)] = [
            ("iOS", "iOS / iPadOS"),
            ("macOS", "macOS"),
            ("watchOS", "watchOS"),
            ("tvOS", "tvOS"),
            ("visionOS", "visionOS"),
            ("HomePod Software", "audioOS / HomePod"),
            ("AirPods Firmware", "AirPods"),
            ("Bluetooth Headset Firmware", "AirPods（历史）"),
        ]

        // Download every slice with conditional validators. A failed source request leaves the
        // last known-good local data intact, while unchanged slices stay untouched in SwiftData.
        for (index, slice) in slices.enumerated() {
            let base = 0.72 * Double(index) / Double(slices.count)
            let span = 0.72 / Double(slices.count)

            progress(
                IngestProgress(
                    phase: "下载 \(slice.label) 目录…",
                    fraction: base + span * 0.08,
                    recordsImported: imported
                )
            )

            let forceReload = !existing.contains { release in
                releaseBelongs(to: slice.path, osStr: release.osStr)
            }
            let fetchResult = try await client.fetchMainDump(
                osTypePath: slice.path,
                forceReload: forceReload
            )

            guard case let .modified(dump) = fetchResult else {
                unchangedSlices += 1
                progress(
                    IngestProgress(
                        phase: "\(slice.label) 无变化，保留本地目录…",
                        fraction: base + span * 0.95,
                        recordsImported: imported
                    )
                )
                continue
            }

            changedSlices.insert(slice.path)
            let dtos = dump.firmwares
            skipped += dump.decodeFailures

            progress(
                IngestProgress(
                    phase: "准备 \(slice.label)（\(dtos.count) 条）…",
                    fraction: base + span * 0.35,
                    recordsImported: imported
                )
            )

            for (offset, dto) in dtos.enumerated() {
                guard let mapped = mapDTO(dto) else {
                    skipped += 1
                    continue
                }

                staged.append(mapped)
                imported += 1
                byOS[mapped.release.osStr, default: 0] += 1

                if offset > 0, offset % 500 == 0 {
                    let local = Double(offset) / Double(max(dtos.count, 1))
                    progress(
                        IngestProgress(
                            phase: "准备 \(slice.label)…",
                            fraction: base + span * (0.35 + 0.6 * min(local, 1)),
                            recordsImported: imported
                        )
                    )
                }
            }
        }

        progress(IngestProgress(phase: "合并本地目录…", fraction: 0.75, recordsImported: imported))
        var merge = MergeStats()
        try modelContext.transaction {
            merge = try mergeIncrementally(
                staged,
                changedSlices: changedSlices,
                existing: existing,
                in: modelContext
            )
        }

        let enrichment = try await enricher.enrich(modelContext: modelContext, progress: progress)

        let finalCount = try modelContext.fetch(FetchDescriptor<FirmwareRelease>()).count
        let duration = Date().timeIntervalSince(started)
        let message =
            "目录 \(finalCount) 条：新增 \(merge.inserted) · 更新 \(merge.updated) · 删除 \(merge.removed) · 未变化源 \(unchangedSlices)/\(slices.count)（跳过 \(skipped)）。\(enrichment.message)。耗时 \(String(format: "%.1f", duration))s"
        progress(IngestProgress(phase: "完成", fraction: 1, recordsImported: imported))

        upsertSnapshot(
            modelContext: modelContext,
            message: message,
            count: finalCount,
            error: nil
        )
        try modelContext.save()

        return IngestReport(
            imported: imported,
            skipped: skipped,
            byOS: byOS,
            duration: duration,
            message: message,
            inserted: merge.inserted,
            updated: merge.updated,
            removed: merge.removed,
            unchangedSlices: unchangedSlices
        )
    }

    // MARK: - Mapping

    private struct MappedRelease {
        var release: FirmwareRelease
        var assets: [FirmwareAsset]
    }

    private func mapDTO(_ dto: AppleDBFirmwareDTO) -> MappedRelease? {
        guard let rawOS = dto.osStr, allowedOS.contains(rawOS) else { return nil }
        // Normalize legacy desktop names into the macOS filter bucket.
        let osStr: String = {
            switch rawOS {
            case "Mac OS X", "OS X": return "macOS"
            case "HomePod Software", "audioOS": return "audioOS"
            case "AirPods Firmware", "Bluetooth Headset Firmware": return "AirPods"
            default: return rawOS
            }
        }()
        guard let version = dto.version, !version.isEmpty else { return nil }
        guard let build = dto.build, !build.isEmpty else { return nil }

        let unique = dto.uniqueBuild
        let channel = ReleaseChannel.derive(
            beta: dto.beta ?? false,
            rc: dto.rc ?? false,
            rsr: dto.rsr ?? false,
            bsi: dto.bsi ?? false,
            isInternal: dto.internal ?? false,
            uniqueBuild: unique,
            key: dto.key
        )
        if channel == .internalBuild { return nil }

        let idBuild: String = {
            if let unique, !unique.isEmpty { return unique }
            return build
        }()
        let id = "\(osStr)|\(idBuild)"
        let releasedAt = Formatters.parseUTCDay(dto.released)
        let signed = mapSigned(dto.signed)

        let major = SeriesIdentity.major(from: version)
        let release = FirmwareRelease(
            id: id,
            osStr: osStr,
            version: version,
            build: build,
            uniqueBuild: unique,
            appleDBKey: dto.key,
            channel: channel,
            releasedAt: releasedAt,
            releaseNotesURLString: dto.releaseNotesURLString,
            securityNotesURLString: dto.securityNotesURLString,
            isCurrent: false,
            signedStatus: signed.status,
            signedDeviceCount: signed.count,
            deviceMapCount: dto.deviceMap?.count ?? 0,
            sourceTag: "appledb",
            seriesMajor: major,
            seriesKey: major.map { SeriesIdentity.seriesKey(osStr: osStr, major: $0) },
            ingestedAt: .now,
            assets: []
        )

        let assets = mapAssets(dto.sources ?? [])
        return MappedRelease(release: release, assets: assets)
    }

    private func mapSigned(_ signed: AppleDBSignedDTO?) -> (status: SignedStatus, count: Int) {
        guard let signed else { return (.unknown, 0) }
        switch signed {
        case .flag(let flag):
            return (flag ? .signed : .unsigned, flag ? 1 : 0)
        case .devices(let devices):
            if devices.isEmpty { return (.unsigned, 0) }
            return (.signed, devices.count)
        }
    }

    private func mapAssets(_ sources: [AppleDBSourceDTO]) -> [FirmwareAsset] {
        var result: [FirmwareAsset] = []
        result.reserveCapacity(min(sources.count, 32))
        var otaCount = 0
        var ipswCount = 0

        for source in sources {
            let type = AssetType(rawValue: (source.type ?? "other").lowercased()) ?? .other
            let link = preferredLink(source.links ?? [])
            guard let urlString = link?.url, !urlString.isEmpty else { continue }

            // Cap assets per release for info-display (avoid thousands of OTA rows).
            switch type {
            case .ota:
                guard otaCount < 3 else { continue }
                otaCount += 1
            case .ipsw:
                guard ipswCount < 8 else { continue }
                ipswCount += 1
            default:
                break
            }

            result.append(
                FirmwareAsset(
                    type: type,
                    urlString: urlString,
                    sizeBytes: source.size?.value,
                    hasDecryptionKey: link?.decryptionKey != nil,
                    deviceCount: source.deviceMap?.count ?? 0
                )
            )
        }
        return result
    }

    private func preferredLink(_ links: [AppleDBLinkDTO]) -> AppleDBLinkDTO? {
        if let preferred = links.first(where: { $0.preferred == true && $0.url != nil }) {
            return preferred
        }
        if let active = links.first(where: { $0.active == true && $0.url != nil }) {
            return active
        }
        return links.first(where: { $0.url != nil })
    }

    private struct MergeStats {
        var inserted = 0
        var updated = 0
        var removed = 0
    }

    private func mergeIncrementally(
        _ staged: [MappedRelease],
        changedSlices: Set<String>,
        existing: [FirmwareRelease],
        in context: ModelContext
    ) throws -> MergeStats {
        var incomingByID: [String: MappedRelease] = [:]
        for mapped in staged {
            incomingByID[mapped.release.id] = mapped
        }

        // Group incoming IDs by normalized osStr: several physical slices can feed one
        // platform (e.g. two AirPods dumps), so removal must be judged per platform.
        var incomingIDsByOS: [String: Set<String>] = [:]
        for mapped in incomingByID.values {
            incomingIDsByOS[mapped.release.osStr, default: []].insert(mapped.release.id)
        }

        var existingByID: [String: FirmwareRelease] = [:]
        existingByID.reserveCapacity(existing.count)
        for release in existing {
            existingByID[release.id] = release
        }

        var stats = MergeStats()
        for mapped in incomingByID.values {
            if let current = existingByID[mapped.release.id] {
                update(current, from: mapped, in: context)
                stats.updated += 1
            } else {
                insert(mapped, in: context)
                stats.inserted += 1
            }
        }

        for release in existing {
            // Delete only when EVERY slice feeding this platform re-downloaded; otherwise a
            // 304 slice would look empty and its releases would be removed by mistake.
            let feeding = sourceSlices(for: release.osStr)
            guard !feeding.isEmpty, feeding.allSatisfy(changedSlices.contains) else { continue }
            let incomingIDs = incomingIDsByOS[release.osStr, default: []]
            if !incomingIDs.contains(release.id) {
                context.delete(release)
                stats.removed += 1
            }
        }

        try context.save()
        return stats
    }

    private func insert(_ mapped: MappedRelease, in context: ModelContext) {
        context.insert(mapped.release)
        replaceAssets(on: mapped.release, with: mapped.assets, in: context)
    }

    private func update(
        _ current: FirmwareRelease,
        from mapped: MappedRelease,
        in context: ModelContext
    ) {
        let incoming = mapped.release
        current.osStr = incoming.osStr
        current.version = incoming.version
        current.build = incoming.build
        current.uniqueBuild = incoming.uniqueBuild
        current.appleDBKey = incoming.appleDBKey
        current.channelRaw = incoming.channelRaw
        current.releasedAt = incoming.releasedAt
        current.releaseNotesURLString = incoming.releaseNotesURLString
        current.securityNotesURLString = incoming.securityNotesURLString
        current.isCurrent = incoming.isCurrent
        current.signedStatusRaw = incoming.signedStatusRaw
        current.signedDeviceCount = incoming.signedDeviceCount
        current.deviceMapCount = incoming.deviceMapCount
        current.sourceTag = incoming.sourceTag
        current.seriesMajor = incoming.seriesMajor
        current.seriesKey = incoming.seriesKey
        current.ingestedAt = incoming.ingestedAt
        replaceAssets(on: current, with: mapped.assets, in: context)
    }

    private func replaceAssets(
        on release: FirmwareRelease,
        with assets: [FirmwareAsset],
        in context: ModelContext
    ) {
        let previous = release.assets
        release.assets = []
        for asset in previous {
            context.delete(asset)
        }
        for asset in assets {
            asset.release = release
            release.assets.append(asset)
            context.insert(asset)
        }
    }

    /// Physical AppleDB slices that feed a normalized platform.
    private func sourceSlices(for osStr: String) -> [String] {
        switch osStr {
        case "iOS", "iPadOS": return ["iOS"]
        case "macOS": return ["macOS"]
        case "watchOS": return ["watchOS"]
        case "tvOS": return ["tvOS"]
        case "visionOS": return ["visionOS"]
        case "audioOS": return ["HomePod Software"]
        case "AirPods": return ["AirPods Firmware", "Bluetooth Headset Firmware"]
        default: return []
        }
    }

    private func releaseBelongs(to slice: String, osStr: String) -> Bool {
        sourceSlices(for: osStr).contains(slice)
    }

    private func upsertSnapshot(
        modelContext: ModelContext,
        message: String,
        count: Int,
        error: String?
    ) {
        let descriptor = FetchDescriptor<IngestSnapshot>(
            predicate: #Predicate { $0.id == "default" }
        )
        let snapshot: IngestSnapshot
        if let found = try? modelContext.fetch(descriptor).first {
            snapshot = found
        } else {
            snapshot = IngestSnapshot()
            modelContext.insert(snapshot)
        }
        if error == nil {
            snapshot.lastSuccessAt = .now
            snapshot.lastError = nil
        } else {
            snapshot.lastError = error
        }
        snapshot.lastMessage = message
        snapshot.lastRecordCount = count
    }
}
