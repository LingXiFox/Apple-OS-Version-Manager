//
//  DevRSSClient.swift
//  Apple Operation System Manage
//
//  Public Beta discovery: Developer RSS + MacRumors seed articles + local seed JSON.
//  Apple often ships Public Beta as the *same build* as a Developer Beta, and only
//  labels it "Public Beta" on beta.apple.com / press coverage — not on Developer RSS.
//

import Foundation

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

    /// `iOS 27.0 Public Beta 2 (24A5390f)`
    private let publicWithBuild = try! NSRegularExpression(
        pattern:
            #"(?i)(iOS|iPadOS|macOS|watchOS|tvOS|visionOS)\s+(\d+(?:\.\d+)*)\s+Public\s+Beta\s+(\d+)\s*\(([^)]+)\)"#
    )

    /// Loose: OS + version + Public Beta number + later build in the same title.
    private let publicLoose = try! NSRegularExpression(
        pattern:
            #"(?i)(iOS|iPadOS|macOS)\s+(\d+(?:\.\d+)*)[^\n(]*Public\s+Beta\s+(\d+)[^\n(]*\(([^)]+)\)"#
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
    func fetchPublicBetaRecords() async throws -> [PublicBetaRecord] {
        var hits: [PublicBetaRecord] = []
        hits += (try? await fetchFromDeveloperRSS()) ?? []
        hits += (try? await fetchFromMacRumors()) ?? []
        return dedupe(hits)
    }

    // MARK: - Developer RSS

    private func fetchFromDeveloperRSS() async throws -> [PublicBetaRecord] {
        let urls = [
            URL(string: "https://developer.apple.com/news/releases/rss/releases.rss")!,
            URL(string: "https://developer.apple.com/news/rss/news.rss")!,
        ]
        var hits: [PublicBetaRecord] = []
        for url in urls {
            guard let text = try? await getString(url) else { continue }
            for title in extractTitles(from: text) {
                hits += parsePublicTitles(title, source: "dev-rss")
            }
        }
        return hits
    }

    // MARK: - MacRumors (reliable for "Public Beta N" + build in article body)

    private func fetchFromMacRumors() async throws -> [PublicBetaRecord] {
        var hits: [PublicBetaRecord] = []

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

    private func parseMacRumorsArticle(url: URL, html: String) -> [PublicBetaRecord] {
        let path = url.path.lowercased()
        let headline = extractOpenGraphTitle(from: html)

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

        guard let version = inferVersion(path: path, headline: headline),
              let betaNumber = inferBetaNumber(path: path, headline: headline),
              let releasedAt = inferArticleDate(path: path)
        else { return [] }

        // Only accept an explicit firmware-style build. Articles without one are covered by
        // the checked-in seed instead of guessing a Developer Beta mapping.
        let buildPatterns = [
            #"(?i)(?:same\s+build\s+as[^()]{0,80}\(|build(?:\s*number)?\s*(?:is\s*)?)(\d{2}[A-Z]\d{2,}[A-Za-z]?)"#,
            #"(?i)\((\d{2}[A-Z]\d{2,}[A-Za-z]?)\)"#,
        ]
        var builds: [String] = []
        for pat in buildPatterns {
            guard let re = try? NSRegularExpression(pattern: pat) else { continue }
            let range = NSRange(html.startIndex..., in: html)
            re.enumerateMatches(in: html, range: range) { match, _, _ in
                guard let match, let r = Range(match.range(at: 1), in: html) else { return }
                builds.append(String(html[r]))
            }
        }

        var seen = Set<String>()
        builds = builds.filter { seen.insert($0).inserted }
        guard let build = builds.first else { return [] }

        var hits = [
            PublicBetaRecord(
                osStr: osStr,
                version: version,
                betaNumber: betaNumber,
                build: build,
                releasedAt: releasedAt,
                title: "\(osStr) \(version) Public Beta \(betaNumber) (\(build))",
                source: "macrumors"
            )
        ]

        if osStr == "iOS", headline.localizedCaseInsensitiveContains("iPadOS") {
            hits.append(
                PublicBetaRecord(
                    osStr: "iPadOS",
                    version: version,
                    betaNumber: betaNumber,
                    build: build,
                    releasedAt: releasedAt,
                    title: "iPadOS \(version) Public Beta \(betaNumber) (\(build))",
                    source: "macrumors"
                )
            )
        }
        return hits
    }

    private func extractOpenGraphTitle(from html: String) -> String {
        let pattern = #"<meta[^>]+property=[\"']og:title[\"'][^>]+content=[\"']([^\"']+)[\"']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html)
        else { return "" }
        return String(html[range])
    }

    private func inferVersion(path: String, headline: String) -> String? {
        let source = "\(path) \(headline)"
        let pattern = #"(?i)(?:ios|ipados|macos(?:\s+tahoe)?)\D+(\d{1,2})[.-](\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
              let majorRange = Range(match.range(at: 1), in: source),
              let minorRange = Range(match.range(at: 2), in: source)
        else { return nil }
        return "\(source[majorRange]).\(source[minorRange])"
    }

    private func inferBetaNumber(path: String, headline: String) -> Int? {
        if let regex = try? NSRegularExpression(pattern: #"public-beta-(\d+)"#),
           let match = regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)),
           let range = Range(match.range(at: 1), in: path)
        {
            return Int(path[range])
        }

        let words = [
            "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5,
            "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9,
        ]
        let lower = headline.lowercased()
        return words.first(where: { lower.contains($0.key) })?.value
    }

    private func inferArticleDate(path: String) -> Date? {
        let pattern = #"/(\d{4})/(\d{2})/(\d{2})/"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)),
              let yearRange = Range(match.range(at: 1), in: path),
              let monthRange = Range(match.range(at: 2), in: path),
              let dayRange = Range(match.range(at: 3), in: path)
        else { return nil }
        return PublicBetaRecord.parseDay("\(path[yearRange])-\(path[monthRange])-\(path[dayRange])")
    }

    // MARK: - Title parsing

    private func parsePublicTitles(_ title: String, source: String) -> [PublicBetaRecord] {
        guard title.localizedCaseInsensitiveContains("Public Beta") else { return [] }
        let range = NSRange(title.startIndex..., in: title)

        if let match = publicWithBuild.firstMatch(in: title, range: range),
           match.numberOfRanges >= 5,
           let osR = Range(match.range(at: 1), in: title),
           let versionR = Range(match.range(at: 2), in: title),
           let betaR = Range(match.range(at: 3), in: title),
           let buildR = Range(match.range(at: 4), in: title),
           let betaNumber = Int(title[betaR])
        {
            let os = String(title[osR])
            let version = String(title[versionR])
            let build = String(title[buildR]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !build.isEmpty else { return [] }
            return [
                PublicBetaRecord(
                    osStr: os,
                    version: version,
                    betaNumber: betaNumber,
                    build: build,
                    releasedAt: nil,
                    title: title,
                    source: source
                )
            ]
        }

        if let match = publicLoose.firstMatch(in: title, range: range),
           match.numberOfRanges >= 5,
           let osR = Range(match.range(at: 1), in: title),
           let versionR = Range(match.range(at: 2), in: title),
           let betaR = Range(match.range(at: 3), in: title),
           let buildR = Range(match.range(at: 4), in: title),
           let betaNumber = Int(title[betaR])
        {
            let os = String(title[osR])
            let version = String(title[versionR])
            let build = String(title[buildR]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !build.isEmpty else { return [] }
            return [
                PublicBetaRecord(
                    osStr: os,
                    version: version,
                    betaNumber: betaNumber,
                    build: build,
                    releasedAt: nil,
                    title: title,
                    source: source
                )
            ]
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

    private func dedupe(_ hits: [PublicBetaRecord]) -> [PublicBetaRecord] {
        var seen = Set<String>()
        var out: [PublicBetaRecord] = []
        for h in hits {
            if seen.insert(h.key).inserted { out.append(h) }
        }
        return out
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
