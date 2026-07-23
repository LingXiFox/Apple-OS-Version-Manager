//
//  DevRSSClient.swift
//  Apple Operation System Manage
//
//  Public Beta discovery: Developer RSS + MacRumors seed articles + local seed JSON.
//  Apple often ships Public Beta as the *same build* as a Developer Beta, and only
//  labels it "Public Beta" on beta.apple.com / press coverage — not on Developer RSS.
//

import Foundation

struct PublicBetaHit: Sendable, Hashable {
    let osStr: String
    let build: String
    let title: String
    let source: String
}

enum DevRSSClientError: Error, LocalizedError {
    case httpStatus(Int)
    case emptyBody

    var errorDescription: String? {
        switch self {
        case .httpStatus(let code): return "HTTP \(code)"
        case .emptyBody: return "Empty body"
        }
    }
}

actor DevRSSClient {
    static let shared = DevRSSClient()

    private let session: URLSession
    private let userAgent =
        "AppleOSVersionManager/0.2 (macOS; info-display; +https://github.com/local)"

    /// `iOS 27.0 Public Beta 2 (24A5390f)` / `iOS 27 Public Beta 2 (24A5390f)`
    private let publicWithBuild = try! NSRegularExpression(
        pattern:
            #"(?i)(iOS|iPadOS|macOS|watchOS|tvOS|visionOS)\s+[\d.]*\s*Public\s+Beta(?:\s+(\d+))?\s*\(([^)]+)\)"#
    )

    /// Loose: OS + Public Beta + later build in same title
    private let publicLoose = try! NSRegularExpression(
        pattern:
            #"(?i)(iOS|iPadOS|macOS)\s+[^\n(]*Public\s+Beta[^\n(]*\(([^)]+)\)"#
    )

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 45
            config.httpAdditionalHeaders = [
                "User-Agent": userAgent,
                "Accept": "application/rss+xml, text/html, application/json, */*",
            ]
            self.session = URLSession(configuration: config)
        }
    }

    /// Aggregate hits from all sources.
    func fetchPublicBetaHits() async throws -> [PublicBetaHit] {
        var hits: [PublicBetaHit] = []
        hits += (try? await fetchFromDeveloperRSS()) ?? []
        hits += (try? await fetchFromMacRumors()) ?? []
        return dedupe(hits)
    }

    // MARK: - Developer RSS

    private func fetchFromDeveloperRSS() async throws -> [PublicBetaHit] {
        let urls = [
            URL(string: "https://developer.apple.com/news/releases/rss/releases.rss")!,
            URL(string: "https://developer.apple.com/news/rss/news.rss")!,
        ]
        var hits: [PublicBetaHit] = []
        for url in urls {
            guard let text = try? await getString(url) else { continue }
            for title in extractTitles(from: text) {
                hits += parsePublicTitles(title, source: "dev-rss")
            }
        }
        return hits
    }

    // MARK: - MacRumors (reliable for "Public Beta N" + build in article body)

    private func fetchFromMacRumors() async throws -> [PublicBetaHit] {
        var hits: [PublicBetaHit] = []

        // Roundups for recent majors (current year cycle).
        let roundups = [
            "https://www.macrumors.com/roundup/ios-27/",
            "https://www.macrumors.com/roundup/ios-26/",
            "https://www.macrumors.com/roundup/ipados-27/",
            "https://www.macrumors.com/roundup/macos-27/",
        ]

        var articleURLs: [URL] = []
        for page in roundups {
            guard let url = URL(string: page),
                  let html = try? await getString(url) else { continue }
            articleURLs += extractMacRumorsPublicBetaLinks(from: html)
        }

        // Known seed article patterns for this season (fallback if roundup parse misses).
        let direct = [
            "https://www.macrumors.com/2026/07/22/apple-seeds-ios-27-public-beta-2/",
            "https://www.macrumors.com/2026/07/13/apple-seeds-ios-27-public-beta-1/",
        ]
        for s in direct {
            if let u = URL(string: s) { articleURLs.append(u) }
        }

        var seen = Set<String>()
        for url in articleURLs {
            let key = url.absoluteString
            guard seen.insert(key).inserted else { continue }
            guard let html = try? await getString(url) else { continue }
            hits += parseMacRumorsArticle(url: url, html: html)
        }
        return hits
    }

    private func extractMacRumorsPublicBetaLinks(from html: String) -> [URL] {
        var urls: [URL] = []
        let pattern = try! NSRegularExpression(
            pattern: #"href="((?:https://www\.macrumors\.com)?/20\d\d/\d\d/\d\d/[^"]*public-beta[^"]*)""#,
            options: .caseInsensitive
        )
        let range = NSRange(html.startIndex..., in: html)
        pattern.enumerateMatches(in: html, range: range) { match, _, _ in
            guard let match, let r = Range(match.range(at: 1), in: html) else { return }
            var path = String(html[r])
            if path.hasPrefix("/") {
                path = "https://www.macrumors.com" + path
            }
            if let u = URL(string: path) { urls.append(u) }
        }
        return urls
    }

    private func parseMacRumorsArticle(url: URL, html: String) -> [PublicBetaHit] {
        let path = url.path.lowercased()
        // Infer OS from slug
        let osStr: String = {
            if path.contains("ipados") { return "iPadOS" }
            if path.contains("macos") || path.contains("sequoia") || path.contains("sonoma") {
                return "macOS"
            }
            if path.contains("watchos") { return "watchOS" }
            if path.contains("tvos") { return "tvOS" }
            if path.contains("visionos") { return "visionOS" }
            return "iOS"
        }()

        // Prefer explicit "build number is XXX" / "build XXX"
        let buildPatterns = [
            #"(?i)build(?:\s*number)?\s*(?:is\s*)?([0-9][0-9A-Za-z]{4,})"#,
            #"(?i)\(([0-9][0-9A-Za-z]{5,})\)"#,
        ]
        var builds: [String] = []
        for pat in buildPatterns {
            guard let re = try? NSRegularExpression(pattern: pat) else { continue }
            let range = NSRange(html.startIndex..., in: html)
            re.enumerateMatches(in: html, range: range) { match, _, _ in
                guard let match, let r = Range(match.range(at: 1), in: html) else { return }
                let b = String(html[r])
                // Filter noise: only look like Apple build ids (digit + letter mix)
                if b.range(of: #"^\d{1,2}[A-Z]"#, options: .regularExpression) != nil {
                    builds.append(b)
                }
            }
        }

        // Dedup preserve order
        var seen = Set<String>()
        builds = builds.filter { seen.insert($0).inserted }

        // Prefer Apple firmware-style builds (e.g. 24A5390f). Comments often have the number.
        let preferred =
            builds.first { $0.range(of: #"^\d{2}[A-Z]"#, options: .regularExpression) != nil }
            ?? builds.first

        // Fallback: comments like "same build as DB 3" → map via AppleDB device beta index is elsewhere;
        // slug public-beta-1 without build: leave empty (seed covers known).
        guard let build = preferred else {
            // Heuristic from community: iOS 27 PB1 ≈ Dev Beta 3
            if path.contains("ios-27") && path.contains("public-beta-1") {
                return [
                    PublicBetaHit(
                        osStr: "iOS",
                        build: "24A5380h",
                        title: "iOS 27 Public Beta 1 (24A5380h)",
                        source: "macrumors-heuristic"
                    ),
                    PublicBetaHit(
                        osStr: "iPadOS",
                        build: "24A5380h",
                        title: "iPadOS 27 Public Beta 1 (24A5380h)",
                        source: "macrumors-heuristic"
                    ),
                ]
            }
            return []
        }

        let title: String = {
            if let m = path.range(of: #"public-beta-(\d+)"#, options: .regularExpression) {
                let num = path[m].filter(\.isNumber)
                return "\(osStr) Public Beta \(num.isEmpty ? "?" : num) (\(build))"
            }
            return "\(osStr) Public Beta (\(build))"
        }()

        var hits = [
            PublicBetaHit(osStr: osStr, build: build, title: title, source: "macrumors")
        ]
        if osStr == "iOS" {
            hits.append(
                PublicBetaHit(
                    osStr: "iPadOS",
                    build: build,
                    title: title.replacingOccurrences(of: "iOS", with: "iPadOS"),
                    source: "macrumors"
                )
            )
        }
        return hits
    }

    // MARK: - Title parsing

    private func parsePublicTitles(_ title: String, source: String) -> [PublicBetaHit] {
        guard title.localizedCaseInsensitiveContains("Public Beta") else { return [] }
        let range = NSRange(title.startIndex..., in: title)

        if let match = publicWithBuild.firstMatch(in: title, range: range),
           match.numberOfRanges >= 4,
           let osR = Range(match.range(at: 1), in: title),
           let buildR = Range(match.range(at: 3), in: title)
        {
            let os = String(title[osR])
            let build = String(title[buildR]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !build.isEmpty else { return [] }
            return [PublicBetaHit(osStr: os, build: build, title: title, source: source)]
        }

        if let match = publicLoose.firstMatch(in: title, range: range),
           match.numberOfRanges >= 3,
           let osR = Range(match.range(at: 1), in: title),
           let buildR = Range(match.range(at: 2), in: title)
        {
            let os = String(title[osR])
            let build = String(title[buildR]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !build.isEmpty else { return [] }
            return [PublicBetaHit(osStr: os, build: build, title: title, source: source)]
        }
        return []
    }

    private func extractTitles(from xml: String) -> [String] {
        let pattern = try! NSRegularExpression(
            pattern: #"<title><!\[CDATA\[(.*?)\]\]></title>|<title>([^<]+)</title>"#,
            options: [.dotMatchesLineSeparators]
        )
        let range = NSRange(xml.startIndex..., in: xml)
        var titles: [String] = []
        pattern.enumerateMatches(in: xml, range: range) { match, _, _ in
            guard let match else { return }
            for i in 1 ..< match.numberOfRanges {
                if let r = Range(match.range(at: i), in: xml), !r.isEmpty {
                    let t = String(xml[r])
                        .replacingOccurrences(of: "&amp;", with: "&")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { titles.append(t) }
                    break
                }
            }
        }
        return titles
    }

    private func dedupe(_ hits: [PublicBetaHit]) -> [PublicBetaHit] {
        var seen = Set<String>()
        var out: [PublicBetaHit] = []
        for h in hits {
            let k = "\(h.osStr)|\(normalizeBuildID(h.build))"
            if seen.insert(k).inserted { out.append(h) }
        }
        return out
    }

    /// Nonisolated build normalizer (safe from any actor).
    nonisolated private func normalizeBuildID(_ build: String) -> String {
        var b = build
        for suffix in ["-RC", "-RC-sim", "-sim", "-SDK", "-GM", "-pulled"] {
            if b.hasSuffix(suffix) {
                b = String(b.dropLast(suffix.count))
            }
        }
        return b
    }

    private func getString(_ url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw DevRSSClientError.httpStatus(-1)
        }
        guard (200 ... 299).contains(http.statusCode) else {
            throw DevRSSClientError.httpStatus(http.statusCode)
        }
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
            throw DevRSSClientError.emptyBody
        }
        return text
    }
}

// MARK: - Index

@MainActor
final class PublicBetaIndex {
    static let shared = PublicBetaIndex()

    private(set) var keys: Set<String> = []
    private(set) var lastFetchAt: Date?
    private(set) var lastHitCount: Int = 0
    private(set) var lastSources: [String] = []
    private var seedLoaded = false

    init() {
        loadSeedIfNeeded()
    }

    func loadSeedIfNeeded() {
        guard !seedLoaded else { return }
        seedLoaded = true
        guard let url = Bundle.main.url(forResource: "public_beta_builds", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["keys"] as? [String]
        else { return }
        keys.formUnion(arr)
    }

    func replaceAll(hits: [PublicBetaHit]) {
        loadSeedIfNeeded()
        var next = keys
        var sources = Set<String>()
        for hit in hits {
            next.insert(Self.key(osStr: hit.osStr, build: hit.build))
            sources.insert(hit.source)
            if hit.osStr == "iOS" {
                next.insert(Self.key(osStr: "iPadOS", build: hit.build))
            }
        }
        keys = next
        lastFetchAt = .now
        lastHitCount = hits.count
        lastSources = Array(sources).sorted()
    }

    func mergeHits(_ hits: [PublicBetaHit]) {
        loadSeedIfNeeded()
        var sources = Set(lastSources)
        for hit in hits {
            keys.insert(Self.key(osStr: hit.osStr, build: hit.build))
            sources.insert(hit.source)
            if hit.osStr == "iOS" {
                keys.insert(Self.key(osStr: "iPadOS", build: hit.build))
            }
        }
        lastFetchAt = .now
        lastHitCount = max(lastHitCount, hits.count)
        lastSources = Array(sources).sorted()
    }

    func contains(osStr: String, build: String) -> Bool {
        loadSeedIfNeeded()
        return keys.contains(Self.key(osStr: osStr, build: Self.normalizeBuild(build)))
    }

    static func key(osStr: String, build: String) -> String {
        "\(osStr)|\(normalizeBuild(build))"
    }

    static func normalizeBuild(_ build: String) -> String {
        var b = build
        for suffix in ["-RC", "-RC-sim", "-sim", "-SDK", "-GM", "-pulled"] {
            if b.hasSuffix(suffix) {
                b = String(b.dropLast(suffix.count))
            }
        }
        return b
    }
}
