//
//  FirmwareRelease.swift
//  Apple Operation System Manage
//

import Foundation
import SwiftData

@Model
final class FirmwareRelease {
    /// `{osStr}|{uniqueBuild ?? build}`
    @Attribute(.unique) var id: String

    var osStr: String
    var version: String
    var build: String
    var uniqueBuild: String?
    var appleDBKey: String?

    /// `ReleaseChannel.rawValue`
    var channelRaw: String

    var releasedAt: Date?
    var releaseNotesURLString: String?
    var securityNotesURLString: String?

    var isCurrent: Bool
    /// `SignedStatus.rawValue`
    var signedStatusRaw: String
    var signedDeviceCount: Int

    var deviceMapCount: Int
    var sourceTag: String

    /// Marketing major, e.g. 26 for "26.5.2" / "27.0 beta 4".
    var seriesMajor: Int?
    /// e.g. "iOS/26" — one roadmap graph per key.
    var seriesKey: String?

    var ingestedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \FirmwareAsset.release)
    var assets: [FirmwareAsset]

    init(
        id: String,
        osStr: String,
        version: String,
        build: String,
        uniqueBuild: String? = nil,
        appleDBKey: String? = nil,
        channel: ReleaseChannel,
        releasedAt: Date? = nil,
        releaseNotesURLString: String? = nil,
        securityNotesURLString: String? = nil,
        isCurrent: Bool = false,
        signedStatus: SignedStatus = .unknown,
        signedDeviceCount: Int = 0,
        deviceMapCount: Int = 0,
        sourceTag: String = "appledb",
        seriesMajor: Int? = nil,
        seriesKey: String? = nil,
        ingestedAt: Date = .now,
        assets: [FirmwareAsset] = []
    ) {
        self.id = id
        self.osStr = osStr
        self.version = version
        self.build = build
        self.uniqueBuild = uniqueBuild
        self.appleDBKey = appleDBKey
        self.channelRaw = channel.rawValue
        self.releasedAt = releasedAt
        self.releaseNotesURLString = releaseNotesURLString
        self.securityNotesURLString = securityNotesURLString
        self.isCurrent = isCurrent
        self.signedStatusRaw = signedStatus.rawValue
        self.signedDeviceCount = signedDeviceCount
        self.deviceMapCount = deviceMapCount
        self.sourceTag = sourceTag
        let major = seriesMajor ?? SeriesIdentity.major(from: version)
        self.seriesMajor = major
        self.seriesKey =
            seriesKey
            ?? major.map { SeriesIdentity.seriesKey(osStr: osStr, major: $0) }
        self.ingestedAt = ingestedAt
        self.assets = assets
    }

    var channel: ReleaseChannel {
        ReleaseChannel(rawValue: channelRaw) ?? .unknown
    }

    var platform: OSPlatform {
        OSPlatform.from(osStr: osStr)
    }

    var signedStatus: SignedStatus {
        SignedStatus(rawValue: signedStatusRaw) ?? .unknown
    }

    var releaseNotesURL: URL? {
        releaseNotesURLString.flatMap(URL.init(string:))
    }

    var securityNotesURL: URL? {
        securityNotesURLString.flatMap(URL.init(string:))
    }

    var primaryIPSW: FirmwareAsset? {
        assets.first(where: { $0.assetType == .ipsw })
    }

    var primaryDisplayAsset: FirmwareAsset? {
        primaryIPSW ?? assets.first
    }

    var displayBuild: String {
        uniqueBuild ?? build
    }
}

extension ReleaseSummary {
    /// Snapshot a main-actor-bound SwiftData model into a Sendable value for graph building.
    @MainActor
    init(_ release: FirmwareRelease) {
        self.init(
            id: release.id,
            osStr: release.osStr,
            version: release.version,
            build: release.build,
            displayBuild: release.displayBuild,
            channel: release.channel,
            releasedAt: release.releasedAt,
            isCurrent: release.isCurrent,
            seriesMajor: release.seriesMajor,
            seriesKey: release.seriesKey
        )
    }
}

@Model
final class FirmwareAsset {
    var typeRaw: String
    var urlString: String
    var sizeBytes: Int64?
    var hasDecryptionKey: Bool
    var deviceCount: Int

    var release: FirmwareRelease?

    init(
        type: AssetType,
        urlString: String,
        sizeBytes: Int64? = nil,
        hasDecryptionKey: Bool = false,
        deviceCount: Int = 0
    ) {
        self.typeRaw = type.rawValue
        self.urlString = urlString
        self.sizeBytes = sizeBytes
        self.hasDecryptionKey = hasDecryptionKey
        self.deviceCount = deviceCount
    }

    var assetType: AssetType {
        AssetType(rawValue: typeRaw) ?? .other
    }

    var url: URL? {
        URL(string: urlString)
    }
}

@Model
final class IngestSnapshot {
    @Attribute(.unique) var id: String
    var lastSuccessAt: Date?
    var lastMessage: String?
    var lastRecordCount: Int
    var lastError: String?

    init(
        id: String = "default",
        lastSuccessAt: Date? = nil,
        lastMessage: String? = nil,
        lastRecordCount: Int = 0,
        lastError: String? = nil
    ) {
        self.id = id
        self.lastSuccessAt = lastSuccessAt
        self.lastMessage = lastMessage
        self.lastRecordCount = lastRecordCount
        self.lastError = lastError
    }
}
