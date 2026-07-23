//
//  CatalogEnricher.swift
//  Apple Operation System Manage
//

import Foundation
import SwiftData

struct EnrichmentReport: Sendable {
    var ipswmeDateHits: Int
    var ipswmeSignedHits: Int
    var gdmfCurrentHits: Int
    var publicBetaHits: Int
    var message: String
}

/// Post-AppleDB enrichment: ipsw.me timestamps/signed + GDMF + Developer RSS public betas.
@MainActor
final class CatalogEnricher {
    private let ipswMe: IPSWMeClient
    private let gdmf: GDMFClient
    private let devRSS: DevRSSClient

    init(
        ipswMe: IPSWMeClient = .shared,
        gdmf: GDMFClient = .shared,
        devRSS: DevRSSClient = .shared
    ) {
        self.ipswMe = ipswMe
        self.gdmf = gdmf
        self.devRSS = devRSS
    }

    func enrich(
        modelContext: ModelContext,
        progress: @escaping @MainActor (IngestProgress) -> Void
    ) async throws -> EnrichmentReport {
        var dateHits = 0
        var signedHits = 0
        var gdmfHits = 0
        var publicBetaHits = 0

        // Index local releases by (os, build) for O(1) merge.
        let all = try modelContext.fetch(FetchDescriptor<FirmwareRelease>())
        var byOSBuild: [String: [FirmwareRelease]] = [:]
        byOSBuild.reserveCapacity(all.count)
        for release in all {
            let key = "\(release.osStr)|\(release.build)"
            byOSBuild[key, default: []].append(release)
            // Also index uniqueBuild when different (RC keys etc.)
            if let unique = release.uniqueBuild, unique != release.build {
                let ukey = "\(release.osStr)|\(unique)"
                byOSBuild[ukey, default: []].append(release)
            }
        }

        // --- ipsw.me /releases ---
        progress(
            IngestProgress(phase: "合并 ipsw.me 发布时间…", fraction: 0.82, recordsImported: all.count)
        )
        do {
            let events = try await ipswMe.fetchReleaseEvents()
            for event in events {
                let key = "\(event.osStr)|\(event.build)"
                guard let matches = byOSBuild[key] else { continue }
                for release in matches {
                    // ipsw.me provides second-level timestamps — prefer over AppleDB day.
                    let previous = release.releasedAt
                    if previous != event.releasedAt {
                        release.releasedAt = event.releasedAt
                        dateHits += 1
                    }
                    appendSourceTag(release, "ipsw.me")
                }
            }
            try modelContext.save()
        } catch {
            // Non-fatal: AppleDB catalog still usable.
            progress(
                IngestProgress(
                    phase: "ipsw.me 合并跳过：\(error.localizedDescription)",
                    fraction: 0.85,
                    recordsImported: all.count
                )
            )
        }

        // --- GDMF current / BSI ---
        progress(
            IngestProgress(phase: "标记 GDMF 当前可用…", fraction: 0.9, recordsImported: all.count)
        )
        var currentVersions: Set<String> = []
        do {
            let marks = try await gdmf.fetchCurrentMarks()

            // Reset previous current flags.
            for release in all {
                release.isCurrent = false
            }

            for mark in marks {
                let osTargets: [String]
                switch mark.osFamily {
                case "iOS":
                    osTargets = ["iOS", "iPadOS"]
                case "macOS":
                    osTargets = ["macOS"]
                default:
                    osTargets = [mark.osFamily]
                }

                for os in osTargets {
                    let key = "\(os)|\(mark.build)"
                    guard let matches = byOSBuild[key] else { continue }
                    for release in matches {
                        // Prefer release channel for PublicAssetSets; BSI marks for bsi channel.
                        if mark.isBSI {
                            if release.channel == .bsi || release.channel == .release
                                || release.version.contains("(")
                            {
                                release.isCurrent = true
                                gdmfHits += 1
                                appendSourceTag(release, "gdmf")
                            }
                        } else if release.channel == .release || release.channel == .rc {
                            release.isCurrent = true
                            gdmfHits += 1
                            appendSourceTag(release, "gdmf")
                        }
                    }
                }
                currentVersions.insert(mark.productVersion)
            }
            try modelContext.save()
        } catch {
            progress(
                IngestProgress(
                    phase: "GDMF 合并跳过：\(error.localizedDescription)",
                    fraction: 0.92,
                    recordsImported: all.count
                )
            )
        }

        // --- ipsw.me signed for currently available marketing versions (bounded) ---
        progress(
            IngestProgress(phase: "刷新当前版本签名状态…", fraction: 0.95, recordsImported: all.count)
        )
        let versionsToProbe = Array(currentVersions.prefix(40))
        for version in versionsToProbe {
            do {
                let firmwares = try await ipswMe.fetchFirmwares(version: version)
                guard !firmwares.isEmpty else { continue }

                // Group by buildid
                var byBuild: [String: [IPSWMeFirmwareDTO]] = [:]
                for fw in firmwares {
                    guard let build = fw.buildid else { continue }
                    byBuild[build, default: []].append(fw)
                }

                for (build, rows) in byBuild {
                    let signedCount = rows.filter { $0.signed == true }.count
                    let anyUnsigned = rows.contains { $0.signed == false }
                    let status: SignedStatus =
                        signedCount > 0 ? .signed : (anyUnsigned ? .unsigned : .unknown)

                    // Apply to iOS / iPadOS / macOS rows with this build.
                    for os in ["iOS", "iPadOS", "macOS"] {
                        let key = "\(os)|\(build)"
                        guard let matches = byOSBuild[key] else { continue }
                        for release in matches where release.channel == .release || release.isCurrent {
                            release.signedStatusRaw = status.rawValue
                            if signedCount > 0 {
                                release.signedDeviceCount = signedCount
                            }
                            if let firstDate = rows.compactMap(\.releasedate).first,
                               let parsed = Formatters.parseISO8601(firstDate)
                            {
                                release.releasedAt = parsed
                            }
                            appendSourceTag(release, "ipsw.me")
                            signedHits += 1
                        }
                    }
                }
                // Gentle rate limit
                try await Task.sleep(for: .milliseconds(150))
            } catch {
                continue
            }
        }
        try modelContext.save()

        // --- Developer RSS Public Beta builds ---
        progress(
            IngestProgress(phase: "解析 Developer RSS 公测…", fraction: 0.97, recordsImported: all.count)
        )
        do {
            let hits = try await devRSS.fetchPublicBetaHits()
            PublicBetaIndex.shared.replaceAll(hits: hits)
            publicBetaHits = hits.count
            // Promote channel when we can match a beta row
            for hit in hits {
                for os in ([hit.osStr] + (hit.osStr == "iOS" ? ["iPadOS"] : [])) {
                    let key = "\(os)|\(hit.build)"
                    if let matches = byOSBuild[key] {
                        for release in matches where release.channel == .beta {
                            // Keep raw channel as beta; virtual public nodes use PublicBetaIndex.
                            appendSourceTag(release, "dev-rss")
                        }
                    }
                    // Also try uniqueBuild keys
                    let variants = all.filter {
                        $0.osStr == os
                            && (PublicBetaIndex.normalizeBuild($0.build) == hit.build
                                || PublicBetaIndex.normalizeBuild($0.displayBuild) == hit.build)
                    }
                    for release in variants where release.channel == .beta {
                        appendSourceTag(release, "dev-rss")
                    }
                }
            }
            try modelContext.save()
        } catch {
            progress(
                IngestProgress(
                    phase: "公测 RSS 跳过：\(error.localizedDescription)",
                    fraction: 0.98,
                    recordsImported: all.count
                )
            )
        }

        let message =
            "增强：时间 \(dateHits) · 签名 \(signedHits) · 当前可用 \(gdmfHits) · 公测RSS \(publicBetaHits)"
        return EnrichmentReport(
            ipswmeDateHits: dateHits,
            ipswmeSignedHits: signedHits,
            gdmfCurrentHits: gdmfHits,
            publicBetaHits: publicBetaHits,
            message: message
        )
    }

    private func appendSourceTag(_ release: FirmwareRelease, _ tag: String) {
        let parts = release.sourceTag.split(separator: "+").map(String.init)
        guard !parts.contains(tag) else { return }
        release.sourceTag = (parts + [tag]).joined(separator: "+")
    }
}
