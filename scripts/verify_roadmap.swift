#!/usr/bin/env swift
// Offline verification of series parsing + roadmap graph (no app UI).
// Run: swift scripts/verify_roadmap.swift

import Foundation

// Minimal mirrors of production logic for CI-like check

func major(from version: String) -> Int? {
    let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
    let pattern = #"(\d{1,2})\.\d+"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
    let range = NSRange(trimmed.startIndex..., in: trimmed)
    guard let match = regex.firstMatch(in: trimmed, range: range),
          let r = Range(match.range(at: 1), in: trimmed),
          let v = Int(trimmed[r]), (1...99).contains(v) else { return nil }
    return v
}

func isSDKOrSim(version: String, build: String) -> Bool {
    let blob = "\(version) \(build)".lowercased()
    if blob.contains("simulator") || blob.contains("-sim") { return true }
    if blob.contains("sdk") || blob.contains("-sdk") { return true }
    return false
}

struct Item {
    var os: String
    var version: String
    var build: String
    var channel: String // beta, release, rc, bsi
    var date: String
}

let samples: [Item] = [
    .init(os: "iOS", version: "26.0 beta 1", build: "23A5260n", channel: "beta", date: "2025-06-09"),
    .init(os: "iOS", version: "26.0 beta SDK", build: "23A5260k-SDK", channel: "beta", date: "2025-06-10"),
    .init(os: "iOS", version: "26.0 beta 2", build: "23A5276f", channel: "beta", date: "2025-06-23"),
    .init(os: "iOS", version: "26.0 RC", build: "23A340", channel: "rc", date: "2025-09-09"),
    .init(os: "iOS", version: "26.0", build: "23A341", channel: "release", date: "2025-09-15"),
    .init(os: "iOS", version: "26.3.1 (a)", build: "23D771330a", channel: "bsi", date: "2026-03-17"),
    .init(os: "iOS", version: "18.7.1", build: "22H31", channel: "release", date: "2025-09-29"),
    .init(os: "iOS", version: "27.0 beta 4", build: "24A5390f", channel: "beta", date: "2026-07-20"),
]

var series: [String: Int] = [:]
var kept: [Item] = []
for s in samples {
    guard let m = major(from: s.version) else {
        print("FAIL parse", s.version)
        exit(1)
    }
    let key = "\(s.os)/\(m)"
    if isSDKOrSim(version: s.version, build: s.build) {
        print("FILTER sdk/sim:", s.version, s.build)
        continue
    }
    series[key, default: 0] += 1
    kept.append(s)
}

print("series counts:", series)
assert(series["iOS/26"] == 5, "expected 5 device nodes in iOS/26 after filter, got \(series["iOS/26"] ?? -1)")
assert(series["iOS/18"] == 1)
assert(series["iOS/27"] == 1)
assert(!kept.contains(where: { $0.build.contains("SDK") }), "SDK should be filtered")

// Public virtual: same build on dev + public
let publicBuilds: Set<String> = ["23A5276f"]
var lanes: [String: [String]] = ["dev": [], "public": [], "release": [], "security": []]
for s in kept where major(from: s.version) == 26 {
    switch s.channel {
    case "beta":
        lanes["dev", default: []].append(s.build)
        if publicBuilds.contains(s.build) {
            lanes["public", default: []].append(s.build + "#public")
        }
    case "rc", "release":
        lanes["release", default: []].append(s.build)
    case "bsi":
        lanes["security", default: []].append(s.build)
    default: break
    }
}
print("lanes:", lanes)
assert(lanes["public"]?.count == 1, "public virtual node missing")
assert((lanes["dev"]?.count ?? 0) >= 2)
assert((lanes["release"]?.count ?? 0) >= 1)
assert((lanes["security"]?.count ?? 0) == 1)

// Cross edges count expected: 1 dev->public, >=1 beta->release, 1 release->bsi
print("OK verify_roadmap.swift")
