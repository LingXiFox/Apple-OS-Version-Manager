//
//  GDMFClient.swift
//  Apple Operation System Manage
//

import Foundation

// MARK: - DTOs

nonisolated struct GDMFResponseDTO: Decodable, Sendable {
    let PublicAssetSets: [String: [GDMFAssetDTO]]?
    let AssetSets: [String: [GDMFAssetDTO]]?
    let PublicBackgroundSecurityImprovements: [String: [GDMFBSIAssetDTO]]?
}

nonisolated struct GDMFAssetDTO: Decodable, Sendable {
    let ProductVersion: String?
    let Build: String?
    let PostingDate: String?
    let ExpirationDate: String?
    let SupportedDevices: [String]?
}

nonisolated struct GDMFBSIAssetDTO: Decodable, Sendable {
    let ProductVersion: String?
    let Build: String?
    let ProductVersionExtra: String?
    let PrerequisiteBuild: String?
    let PostingDate: String?
    let ExpirationDate: String?
    let SupportedDevices: [String]?
}

nonisolated struct GDMFCurrentMark: Sendable, Hashable {
    let osFamily: String // iOS | macOS | visionOS
    let productVersion: String
    let build: String
    let isBSI: Bool
    let versionExtra: String?
    let postingDate: String?
    let deviceCount: Int
}

// MARK: - Client

enum GDMFClientError: Error, LocalizedError {
    case httpStatus(Int)
    case emptyBody
    case decode(Error)

    var errorDescription: String? {
        switch self {
        case .httpStatus(let code):
            return "GDMF HTTP \(code)"
        case .emptyBody:
            return "Empty GDMF response"
        case .decode(let error):
            return "GDMF decode failed: \(error.localizedDescription)"
        }
    }
}

actor GDMFClient {
    static let shared = GDMFClient()

    private let endpoint = URL(string: "https://gdmf.apple.com/v2/pmv")!
    private let session: URLSession
    private let userAgent = "AppleOSVersionManager/0.1 (macOS; info-display)"

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 60
            config.timeoutIntervalForResource = 120
            config.httpAdditionalHeaders = [
                "User-Agent": userAgent,
                "Accept": "application/json",
            ]
            self.session = URLSession(configuration: config)
        }
    }

    func fetchCurrentMarks() async throws -> [GDMFCurrentMark] {
        var request = URLRequest(url: endpoint)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GDMFClientError.httpStatus(-1)
        }
        guard (200 ... 299).contains(http.statusCode) else {
            throw GDMFClientError.httpStatus(http.statusCode)
        }
        guard !data.isEmpty else { throw GDMFClientError.emptyBody }

        do {
            return try Self.parseMarks(from: data)
        } catch let error as GDMFClientError {
            throw error
        } catch {
            throw GDMFClientError.decode(error)
        }
    }

    nonisolated private static func parseMarks(from data: Data) throws -> [GDMFCurrentMark] {
        let dto: GDMFResponseDTO
        do {
            dto = try JSONDecoder().decode(GDMFResponseDTO.self, from: data)
        } catch {
            throw GDMFClientError.decode(error)
        }

        var marks: [GDMFCurrentMark] = []

        for (family, assets) in dto.PublicAssetSets ?? [:] {
            for asset in assets {
                guard let build = asset.Build, !build.isEmpty,
                      let version = asset.ProductVersion
                else { continue }
                marks.append(
                    GDMFCurrentMark(
                        osFamily: family,
                        productVersion: version,
                        build: build,
                        isBSI: false,
                        versionExtra: nil,
                        postingDate: asset.PostingDate,
                        deviceCount: asset.SupportedDevices?.count ?? 0
                    )
                )
            }
        }

        for (family, assets) in dto.PublicBackgroundSecurityImprovements ?? [:] {
            for asset in assets {
                guard let build = asset.Build, !build.isEmpty,
                      let version = asset.ProductVersion
                else { continue }
                marks.append(
                    GDMFCurrentMark(
                        osFamily: family,
                        productVersion: version,
                        build: build,
                        isBSI: true,
                        versionExtra: asset.ProductVersionExtra,
                        postingDate: asset.PostingDate,
                        deviceCount: asset.SupportedDevices?.count ?? 0
                    )
                )
            }
        }

        return marks
    }
}
