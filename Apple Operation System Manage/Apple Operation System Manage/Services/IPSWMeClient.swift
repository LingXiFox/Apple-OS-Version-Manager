//
//  IPSWMeClient.swift
//  Apple Operation System Manage
//

import Foundation

// MARK: - DTOs

struct IPSWMeDayDTO: Decodable, Sendable {
    let date: String?
    let releases: [IPSWMeReleaseEventDTO]?
}

struct IPSWMeReleaseEventDTO: Decodable, Sendable {
    let name: String?
    let date: String?
    let count: Int?
    let type: String?
}

struct IPSWMeFirmwareDTO: Decodable, Sendable {
    let identifier: String?
    let version: String?
    let buildid: String?
    let url: String?
    let filesize: Int64?
    let releasedate: String?
    let signed: Bool?
}

struct IPSWMeParsedEvent: Sendable, Hashable {
    let osStr: String
    let version: String
    let build: String
    let releasedAt: Date
    let type: String
}

// MARK: - Client

enum IPSWMeClientError: Error, LocalizedError {
    case httpStatus(Int)
    case emptyBody
    case decode(Error)

    var errorDescription: String? {
        switch self {
        case .httpStatus(let code):
            return "ipsw.me HTTP \(code)"
        case .emptyBody:
            return "Empty ipsw.me response"
        case .decode(let error):
            return "ipsw.me decode failed: \(error.localizedDescription)"
        }
    }
}

actor IPSWMeClient {
    static let shared = IPSWMeClient()

    private let baseURL = URL(string: "https://api.ipsw.me/v4")!
    private let session: URLSession
    private let userAgent = "AppleOSVersionManager/0.1 (macOS; info-display)"

    private let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// `iOS 26.5.2 (23F84)` — skip OTA / audio noise.
    private let namePattern = try! NSRegularExpression(
        pattern: #"^(iOS|iPadOS|macOS)\s+(.+?)\s+\(([^)]+)\)\s*$"#
    )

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

    /// Full release calendar (~500 days). Used for second-precision timestamps.
    func fetchReleaseEvents() async throws -> [IPSWMeParsedEvent] {
        let url = baseURL.appending(path: "releases")
        let data = try await getData(url)
        let days: [IPSWMeDayDTO]
        do {
            days = try JSONDecoder().decode([IPSWMeDayDTO].self, from: data)
        } catch {
            throw IPSWMeClientError.decode(error)
        }

        var events: [IPSWMeParsedEvent] = []
        events.reserveCapacity(days.count * 4)

        for day in days {
            for item in day.releases ?? [] {
                guard let name = item.name, let dateRaw = item.date else { continue }
                let type = item.type ?? ""
                // Skip pure OTA rows; full restores carry the marketing timeline we want.
                if type.localizedCaseInsensitiveContains("OTA") { continue }
                if name.localizedCaseInsensitiveContains("OTA") { continue }
                guard let releasedAt = parseISO(dateRaw) else { continue }
                guard let parsed = parseName(name) else { continue }
                events.append(
                    IPSWMeParsedEvent(
                        osStr: parsed.os,
                        version: parsed.version,
                        build: parsed.build,
                        releasedAt: releasedAt,
                        type: type
                    )
                )
            }
        }
        return events
    }

    /// Firmwares for a marketing version (all devices). Used to refine signed status.
    func fetchFirmwares(version: String) async throws -> [IPSWMeFirmwareDTO] {
        let encoded = version.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? version
        let url = baseURL.appending(path: "ipsw/\(encoded)")
        let data = try await getData(url)
        do {
            return try JSONDecoder().decode([IPSWMeFirmwareDTO].self, from: data)
        } catch {
            // 404 → empty
            return []
        }
    }

    private func getData(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw IPSWMeClientError.httpStatus(-1)
        }
        if http.statusCode == 404 { return Data("[]".utf8) }
        guard (200 ... 299).contains(http.statusCode) else {
            throw IPSWMeClientError.httpStatus(http.statusCode)
        }
        guard !data.isEmpty else { throw IPSWMeClientError.emptyBody }
        return data
    }

    private func parseISO(_ raw: String) -> Date? {
        isoFractional.date(from: raw) ?? iso.date(from: raw)
    }

    private func parseName(_ name: String) -> (os: String, version: String, build: String)? {
        let range = NSRange(name.startIndex..., in: name)
        guard let match = namePattern.firstMatch(in: name, range: range),
              match.numberOfRanges == 4,
              let osR = Range(match.range(at: 1), in: name),
              let verR = Range(match.range(at: 2), in: name),
              let buildR = Range(match.range(at: 3), in: name)
        else { return nil }
        return (String(name[osR]), String(name[verR]), String(name[buildR]))
    }
}
