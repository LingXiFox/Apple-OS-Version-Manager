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

    /// Back-compat name used by ContentView.
    func ingestPhase1(
        modelContext: ModelContext,
        progress: @escaping @MainActor (IngestProgress) -> Void
    ) async throws -> IngestReport {
        try await ingestCatalog(modelContext: modelContext, progress: progress)
    }

    func ingestCatalog(
        modelContext: ModelContext,
        progress: @escaping @MainActor (IngestProgress) -> Void
    ) async throws -> IngestReport {
        let started = Date()
        var imported = 0
        var skipped = 0
        var byOS: [String: Int] = [:]

        // AppleDB OS slices (iOS dump includes iPadOS; audio may live under other names).
        let slices: [(path: String, label: String)] = [
            ("iOS", "iOS / iPadOS"),
            ("macOS", "macOS"),
            ("watchOS", "watchOS"),
            ("tvOS", "tvOS"),
            ("visionOS", "visionOS"),
        ]

        // Clear previous catalog for allowed platforms so channel renames stay consistent.
        progress(IngestProgress(phase: "清理旧数据…", fraction: 0.02, recordsImported: 0))
        try deleteExisting(in: modelContext)

        // AppleDB occupies 0…0.78 of the progress bar; enrichment 0.78…1.0
        for (index, slice) in slices.enumerated() {
            let base = 0.78 * Double(index) / Double(slices.count)
            let span = 0.78 / Double(slices.count)

            progress(
                IngestProgress(
                    phase: "下载 \(slice.label) 目录…",
                    fraction: base + span * 0.1,
                    recordsImported: imported
                )
            )

            let dump = try await client.fetchMainDump(osTypePath: slice.path)
            let dtos = dump.firmwares
            skipped += dump.decodeFailures

            progress(
                IngestProgress(
                    phase: "导入 \(slice.label)（\(dtos.count) 条）…",
                    fraction: base + span * 0.4,
                    recordsImported: imported
                )
            )

            var batch = 0
            for dto in dtos {
                guard let mapped = mapDTO(dto) else {
                    skipped += 1
                    continue
                }

                modelContext.insert(mapped.release)
                for asset in mapped.assets {
                    asset.release = mapped.release
                    modelContext.insert(asset)
                }

                imported += 1
                byOS[mapped.release.osStr, default: 0] += 1
                batch += 1

                if batch % 200 == 0 {
                    try modelContext.save()
                    let local = Double(batch) / Double(max(dtos.count, 1))
                    progress(
                        IngestProgress(
                            phase: "导入 \(slice.label)…",
                            fraction: base + span * (0.4 + 0.55 * min(local, 1)),
                            recordsImported: imported
                        )
                    )
                }
            }
            try modelContext.save()
        }

        let enrichment = try await enricher.enrich(modelContext: modelContext, progress: progress)

        let duration = Date().timeIntervalSince(started)
        let message =
            "已导入 \(imported) 条（跳过 \(skipped)）。\(enrichment.message)。耗时 \(String(format: "%.1f", duration))s"
        progress(IngestProgress(phase: "完成", fraction: 1, recordsImported: imported))

        upsertSnapshot(
            modelContext: modelContext,
            message: message,
            count: imported,
            error: nil
        )
        try modelContext.save()

        return IngestReport(
            imported: imported,
            skipped: skipped,
            byOS: byOS,
            duration: duration,
            message: message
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

        let id = "\(osStr)|\((unique?.isEmpty == false) ? unique! : build)"
        let releasedAt = parseDay(dto.released)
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

        for source in sources {
            let type = AssetType(rawValue: (source.type ?? "other").lowercased()) ?? .other
            let link = preferredLink(source.links ?? [])
            guard let urlString = link?.url, !urlString.isEmpty else { continue }

            // Cap assets per release for info-display (avoid thousands of OTA rows).
            if type == .ota, result.filter({ $0.assetType == .ota }).count >= 3 {
                continue
            }
            if type == .ipsw, result.filter({ $0.assetType == .ipsw }).count >= 8 {
                continue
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

    private func parseDay(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let day = String(raw.prefix(10))
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: day)
    }

    private func deleteExisting(in context: ModelContext) throws {
        let descriptor = FetchDescriptor<FirmwareRelease>()
        let existing = try context.fetch(descriptor)
        for item in existing {
            context.delete(item)
        }
        try context.save()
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
