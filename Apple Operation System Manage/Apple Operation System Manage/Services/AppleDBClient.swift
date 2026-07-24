//
//  AppleDBClient.swift
//  Apple Operation System Manage
//

import Foundation

// MARK: - DTOs

nonisolated struct AppleDBFirmwareDTO: Decodable, Sendable {
    let osStr: String?
    let version: String?
    let build: String?
    let uniqueBuild: String?
    let key: String?
    let released: String?
    let beta: Bool?
    let rc: Bool?
    let rsr: Bool?
    let bsi: Bool?
    let `internal`: Bool?
    /// AppleDB mixes plain URL strings and `{ "url", "active" }` objects.
    let releaseNotes: AppleDBNotesField?
    let securityNotes: AppleDBNotesField?
    let signed: AppleDBSignedDTO?
    let deviceMap: [String]?
    let sources: [AppleDBSourceDTO]?

    var releaseNotesURLString: String? { releaseNotes?.urlString }
    var securityNotesURLString: String? { securityNotes?.urlString }
}

/// Notes field: string URL **or** `{ "url": "...", "active": bool }`.
nonisolated struct AppleDBNotesField: Decodable, Sendable {
    let urlString: String?

    nonisolated private struct ObjectForm: Decodable {
        let url: String?
        let active: Bool?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            urlString = nil
            return
        }
        if let string = try? container.decode(String.self) {
            urlString = string
            return
        }
        if let object = try? container.decode(ObjectForm.self) {
            urlString = object.url
            return
        }
        urlString = nil
    }
}

nonisolated enum AppleDBSignedDTO: Decodable, Sendable {
    case flag(Bool)
    case devices([String])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .devices([])
            return
        }
        if let flag = try? container.decode(Bool.self) {
            self = .flag(flag)
            return
        }
        if let devices = try? container.decode([String].self) {
            self = .devices(devices)
            return
        }
        // Unknown shape — treat as unsigned rather than failing the whole dump.
        self = .devices([])
    }
}

nonisolated struct AppleDBSourceDTO: Decodable, Sendable {
    let type: String?
    let size: FlexibleInt64?
    let deviceMap: [String]?
    let links: [AppleDBLinkDTO]?
}

/// Accepts JSON int or double (some dumps may widen).
nonisolated struct FlexibleInt64: Decodable, Sendable {
    let value: Int64?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            value = nil
            return
        }
        if let i = try? container.decode(Int64.self) {
            value = i
            return
        }
        if let i = try? container.decode(Int.self) {
            value = Int64(i)
            return
        }
        if let d = try? container.decode(Double.self) {
            value = Int64(d)
            return
        }
        value = nil
    }
}

nonisolated struct AppleDBLinkDTO: Decodable, Sendable {
    let url: String?
    let preferred: Bool?
    let active: Bool?
    let decryptionKey: String?
}

/// Decode array elements independently so one bad record does not fail the dump.
nonisolated struct LossyDecodableArray<Element: Decodable>: Decodable {
    let elements: [Element]
    let failedCount: Int

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decoded: [Element] = []
        var failed = 0
        while !container.isAtEnd {
            do {
                let element = try container.decode(Element.self)
                decoded.append(element)
            } catch {
                // Advance past the bad element.
                _ = try? container.decode(DiscardedJSON.self)
                failed += 1
            }
        }
        elements = decoded
        failedCount = failed
    }
}

/// Consumes any single JSON value while decoding lossy arrays.
nonisolated struct DiscardedJSON: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { return }
        if (try? container.decode(Bool.self)) != nil { return }
        if (try? container.decode(Int.self)) != nil { return }
        if (try? container.decode(Double.self)) != nil { return }
        if (try? container.decode(String.self)) != nil { return }
        if (try? container.decode([DiscardedJSON].self)) != nil { return }
        if (try? container.decode([String: DiscardedJSON].self)) != nil { return }
    }
}

nonisolated struct AppleDBDumpDecodeResult: Sendable {
    let firmwares: [AppleDBFirmwareDTO]
    let decodeFailures: Int
}

nonisolated enum AppleDBFetchResult: Sendable {
    case modified(AppleDBDumpDecodeResult)
    case notModified
}

// MARK: - Client

enum AppleDBClientError: Error, LocalizedError {
    case invalidURL
    case httpStatus(Int)
    case emptyBody
    case decode(Error)
    case allRecordsFailed(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid AppleDB URL"
        case .httpStatus(let code):
            return "AppleDB HTTP \(code)"
        case .emptyBody:
            return "Empty AppleDB response"
        case .decode(let error):
            return "AppleDB decode failed: \(error.localizedDescription)"
        case .allRecordsFailed(let count):
            return "AppleDB decode failed for all \(count) records"
        }
    }
}

actor AppleDBClient {
    static let shared = AppleDBClient()

    private let baseURL = URL(string: "https://api.appledb.dev")!
    private let session: URLSession
    private let userAgent = "AppleOSVersionManager/0.1 (macOS; info-display)"

    private let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 120
            config.timeoutIntervalForResource = 600
            config.httpAdditionalHeaders = [
                "User-Agent": userAgent,
                "Accept": "application/json, application/gzip, */*",
            ]
            self.session = URLSession(configuration: config)
        }
    }

    /// Fetch `/ios/{osType}/main.json.gz`, using persisted validators when available.
    func fetchMainDump(
        osTypePath: String,
        forceReload: Bool = false
    ) async throws -> AppleDBFetchResult {
        let url = baseURL.appending(path: "ios/\(osTypePath)/main.json.gz")
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let validatorPrefix = "AppleDBClient.validator.\(url.absoluteString)"
        let defaults = UserDefaults.standard
        if !forceReload {
            if let etag = defaults.string(forKey: "\(validatorPrefix).etag") {
                request.setValue(etag, forHTTPHeaderField: "If-None-Match")
            }
            if let modified = defaults.string(forKey: "\(validatorPrefix).lastModified") {
                request.setValue(modified, forHTTPHeaderField: "If-Modified-Since")
            }
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppleDBClientError.httpStatus(-1)
        }
        if http.statusCode == 304 {
            return .notModified
        }
        guard (200 ... 299).contains(http.statusCode) else {
            throw AppleDBClientError.httpStatus(http.statusCode)
        }
        guard !data.isEmpty else { throw AppleDBClientError.emptyBody }

        if let etag = http.value(forHTTPHeaderField: "ETag") {
            defaults.set(etag, forKey: "\(validatorPrefix).etag")
        }
        if let modified = http.value(forHTTPHeaderField: "Last-Modified") {
            defaults.set(modified, forKey: "\(validatorPrefix).lastModified")
        }

        let jsonData = try GzipDecompressor.decompress(data)
        do {
            return .modified(try decodeDump(jsonData))
        } catch let error as AppleDBClientError {
            throw error
        } catch {
            throw AppleDBClientError.decode(error)
        }
    }

    /// Per-record decode so polymorphic / legacy fields cannot sink the whole dump.
    nonisolated private func decodeDump(_ jsonData: Data) throws -> AppleDBDumpDecodeResult {
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: jsonData)
        } catch {
            throw AppleDBClientError.decode(error)
        }
        guard let array = root as? [Any] else {
            throw AppleDBClientError.decode(
                NSError(
                    domain: "AppleDBClient",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Root JSON is not an array"]
                )
            )
        }

        let decoder = JSONDecoder()
        var firmwares: [AppleDBFirmwareDTO] = []
        firmwares.reserveCapacity(array.count)
        var failed = 0

        for item in array {
            do {
                let itemData = try JSONSerialization.data(withJSONObject: item)
                let dto = try decoder.decode(AppleDBFirmwareDTO.self, from: itemData)
                firmwares.append(dto)
            } catch {
                failed += 1
            }
        }

        if firmwares.isEmpty, failed > 0 {
            throw AppleDBClientError.allRecordsFailed(failed)
        }
        return AppleDBDumpDecodeResult(firmwares: firmwares, decodeFailures: failed)
    }

    nonisolated func parseReleasedDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let day = String(raw.prefix(10))
        return dayFormatter.date(from: day)
    }

    nonisolated func makeReleaseID(osStr: String, uniqueBuild: String?, build: String) -> String {
        let keyBuild = (uniqueBuild?.isEmpty == false) ? uniqueBuild! : build
        return "\(osStr)|\(keyBuild)"
    }
}
