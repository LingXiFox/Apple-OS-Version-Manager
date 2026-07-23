#!/usr/bin/env python3
"""Phase 0: probe AppleDB / ipsw.me / GDMF / Developer RSS.

Writes compact samples under docs/fixtures/ and a machine-readable report
to docs/fixtures/p0-probe-report.json.

Usage:
  python3 scripts/p0/probe_sources.py
"""

from __future__ import annotations

import json
import re
import ssl
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "docs" / "fixtures"
UA = "AppleOSVersionManager/0.1 (P0-Probe; +local-dev)"
TIMEOUT = 40

CHECKS: list[dict] = []


def log(name: str, ok: bool, **detail) -> None:
    row = {"name": name, "ok": ok, **detail}
    CHECKS.append(row)
    mark = "OK" if ok else "FAIL"
    print(f"[{mark}] {name}" + (f" — {detail}" if detail else ""))


def fetch(url: str, *, binary: bool = False):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "*/*"})
    ctx = ssl.create_default_context()
    with urllib.request.urlopen(req, timeout=TIMEOUT, context=ctx) as resp:
        body = resp.read()
        headers = {k.lower(): v for k, v in resp.headers.items()}
        return resp.status, headers, body if binary else body.decode("utf-8", errors="replace")


def fetch_json(url: str):
    status, headers, text = fetch(url)
    return status, headers, json.loads(text)


def write_json(name: str, data) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / name).write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")


def slim_firmware(d: dict) -> dict:
    sources = d.get("sources") or []
    signed = d.get("signed")
    if isinstance(signed, list) and len(signed) > 5:
        signed = {"type": "list", "count": len(signed), "sample": signed[:3]}
    return {
        "osStr": d.get("osStr"),
        "version": d.get("version"),
        "build": d.get("build"),
        "uniqueBuild": d.get("uniqueBuild"),
        "key": d.get("key"),
        "released": d.get("released"),
        "beta": d.get("beta"),
        "rc": d.get("rc"),
        "rsr": d.get("rsr"),
        "bsi": d.get("bsi"),
        "signed": signed,
        "releaseNotes": d.get("releaseNotes"),
        "securityNotes": d.get("securityNotes"),
        "deviceMap_count": len(d.get("deviceMap") or []),
        "sources_summary": [
            {
                "type": s.get("type"),
                "size": s.get("size"),
                "link_keys": list((s.get("links") or [{}])[0].keys()) if s.get("links") else [],
                "url_prefix": ((s.get("links") or [{}])[0].get("url") or "")[:100],
                "has_decryptionKey": bool((s.get("links") or [{}])[0].get("decryptionKey")),
            }
            for s in sources[:6]
        ],
    }


def probe_appledb() -> None:
    # Release
    url = "https://api.appledb.dev/ios/iOS;22H31.json"
    try:
        status, headers, d = fetch_json(url)
        write_json("appledb-ios-release.json", slim_firmware(d))
        log(
            "appledb.release",
            status == 200 and d.get("version") and d.get("build") == "22H31",
            version=d.get("version"),
            size_ipsw=next((s.get("size") for s in d.get("sources") or [] if s.get("type") == "ipsw"), None),
            cache_control=headers.get("cache-control"),
            cors=headers.get("access-control-allow-origin"),
        )
    except Exception as e:
        log("appledb.release", False, error=str(e))

    # Beta
    try:
        status, _, d = fetch_json("https://api.appledb.dev/ios/iOS;24A5390f.json")
        write_json("appledb-ios-beta.json", slim_firmware(d))
        log(
            "appledb.beta",
            status == 200 and d.get("beta") is True,
            version=d.get("version"),
            beta=d.get("beta"),
        )
    except Exception as e:
        log("appledb.beta", False, error=str(e))

    # RC (key suffix -RC; requires UA — bare urllib can 403)
    try:
        status, _, d = fetch_json("https://api.appledb.dev/ios/iOS;23F77-RC.json")
        write_json("appledb-ios-rc.json", slim_firmware(d))
        log(
            "appledb.rc",
            status == 200 and d.get("rc") is True,
            version=d.get("version"),
            uniqueBuild=d.get("uniqueBuild"),
            key=d.get("key"),
        )
    except Exception as e:
        log("appledb.rc", False, error=str(e))

    # BSI
    try:
        status, _, d = fetch_json("https://api.appledb.dev/ios/iOS;23D771330a.json")
        write_json("appledb-ios-bsi.json", slim_firmware(d))
        log(
            "appledb.bsi",
            status == 200 and d.get("bsi") is True,
            version=d.get("version"),
            bsi=d.get("bsi"),
            source_types=sorted({s.get("type") for s in d.get("sources") or []}),
        )
    except Exception as e:
        log("appledb.bsi", False, error=str(e))

    # Index (note: /ios/iOS/index.json currently mixes iPadOS keys — filter by osStr)
    try:
        status, _, keys = fetch_json("https://api.appledb.dev/ios/iOS/index.json")
        summary = {
            "count": len(keys),
            "head": keys[:5],
            "tail": keys[-5:],
            "ios_count": sum(1 for k in keys if k.startswith("iOS;")),
            "ipados_count": sum(1 for k in keys if k.startswith("iPadOS;")),
            "rc_suffix_count": sum(1 for k in keys if "-RC" in k),
        }
        write_json("appledb-iOS-index.sample.json", summary)
        log(
            "appledb.ios_index",
            status == 200 and summary["count"] > 0,
            **summary,
            note="index may include non-iOS keys; always filter by record.osStr",
        )
    except Exception as e:
        log("appledb.ios_index", False, error=str(e))


def probe_ipswme() -> None:
    # By marketing version (stable)
    try:
        status, _, rows = fetch_json("https://api.ipsw.me/v4/ipsw/26.5.2")
        signed = [r for r in rows if r.get("signed")][:1]
        unsigned = [r for r in rows if not r.get("signed")][:1]
        write_json(
            "ipswme-26.5.2.sample.json",
            {"count": len(rows), "signed_sample": signed, "unsigned_sample": unsigned},
        )
        sample = signed[0] if signed else rows[0]
        log(
            "ipswme.by_version",
            status == 200 and bool(rows),
            count=len(rows),
            buildid=sample.get("buildid"),
            has_url=bool(sample.get("url")),
            has_filesize=sample.get("filesize") is not None,
            releasedate=sample.get("releasedate"),
            signed_true_exists=bool(signed),
        )
    except Exception as e:
        log("ipswme.by_version", False, error=str(e))

    # Beta build must 404
    try:
        status, _, _ = fetch("https://api.ipsw.me/v4/ipsw/iPhone17,1/24A5390f")
        log("ipswme.beta_404", False, status=status, note="expected 404")
    except urllib.error.HTTPError as e:
        log("ipswme.beta_404", e.code == 404, status=e.code)
    except Exception as e:
        log("ipswme.beta_404", False, error=str(e))

    # Releases timeline skeleton
    try:
        status, _, days = fetch_json("https://api.ipsw.me/v4/releases")
        write_json(
            "ipswme-releases.sample.json",
            {"days": len(days), "latest": days[0] if days else None},
        )
        log("ipswme.releases", status == 200 and len(days) > 0, days=len(days))
    except Exception as e:
        log("ipswme.releases", False, error=str(e))

    # RSS
    try:
        status, _, body = fetch("https://api.ipsw.me/v4/timeline.rss")
        (OUT / "ipswme-timeline.rss").write_text(body[:4000])
        log("ipswme.timeline_rss", status == 200 and "<item>" in body, bytes=len(body))
    except Exception as e:
        log("ipswme.timeline_rss", False, error=str(e))

    # Devices
    try:
        status, _, devices = fetch_json("https://api.ipsw.me/v4/devices")
        write_json(
            "ipswme-devices.sample.json",
            {"count": len(devices), "sample": devices[:3]},
        )
        log("ipswme.devices", status == 200 and len(devices) > 0, count=len(devices))
    except Exception as e:
        log("ipswme.devices", False, error=str(e))


def probe_gdmf() -> None:
    """GDMF often fails under stock Python SSL on macOS; fall back to curl."""
    import subprocess

    d = None
    via = "urllib"
    try:
        status, _, d = fetch_json("https://gdmf.apple.com/v2/pmv")
        if status != 200:
            d = None
    except Exception as e:
        via = f"curl (urllib: {e})"
        try:
            proc = subprocess.run(
                [
                    "curl",
                    "-sS",
                    "-A",
                    UA,
                    "--max-time",
                    str(TIMEOUT),
                    "https://gdmf.apple.com/v2/pmv",
                ],
                check=True,
                capture_output=True,
                text=True,
            )
            d = json.loads(proc.stdout)
        except Exception as e2:
            log("gdmf.pmv", False, error=str(e2), urllib_error=str(e))
            return

    if not d:
        log("gdmf.pmv", False, error="empty body")
        return

    slim = {
        "PublicAssetSets": {k: v[:2] for k, v in (d.get("PublicAssetSets") or {}).items()},
        "AssetSets": {k: v[:1] for k, v in (d.get("AssetSets") or {}).items()},
        "PublicBackgroundSecurityImprovements": d.get("PublicBackgroundSecurityImprovements")
        or {},
        "_meta": {
            "via": via,
            "PublicAssetSets_counts": {
                k: len(v) for k, v in (d.get("PublicAssetSets") or {}).items()
            },
            "BSI_counts": {
                k: len(v)
                for k, v in (d.get("PublicBackgroundSecurityImprovements") or {}).items()
            },
        },
    }
    write_json("gdmf-pmv.sample.json", slim)
    bsi_ios = (d.get("PublicBackgroundSecurityImprovements") or {}).get("iOS") or []
    log(
        "gdmf.pmv",
        "PublicAssetSets" in d,
        via=via,
        platforms=list((d.get("PublicAssetSets") or {}).keys()),
        bsi_ios=len(bsi_ios),
        bsi_extra=bsi_ios[0].get("ProductVersionExtra") if bsi_ios else None,
    )

def probe_dev_rss() -> None:
    try:
        status, _, body = fetch(
            "https://developer.apple.com/news/releases/rss/releases.rss"
        )
        (OUT / "dev-releases.rss").write_text(body[:8000])
        titles = re.findall(r"<title>([^<]+)</title>", body)[1:12]  # skip channel title
        os_hits = [
            t
            for t in titles
            if re.search(
                r"(iOS|iPadOS|macOS|watchOS|tvOS|visionOS).*(beta|RC|Release Candidate)",
                t,
                re.I,
            )
        ]
        log(
            "dev.rss",
            status == 200 and bool(titles),
            sample_titles=titles[:6],
            os_beta_like=os_hits[:4],
        )
    except Exception as e:
        log("dev.rss", False, error=str(e))


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    print(f"P0 probe @ {datetime.now(timezone.utc).isoformat()}")
    print(f"fixtures → {OUT}")
    probe_appledb()
    probe_ipswme()
    probe_gdmf()
    probe_dev_rss()

    ok = sum(1 for c in CHECKS if c["ok"])
    report = {
        "probed_at": datetime.now(timezone.utc).isoformat(),
        "user_agent": UA,
        "passed": ok,
        "total": len(CHECKS),
        "checks": CHECKS,
    }
    write_json("p0-probe-report.json", report)
    print(f"\nResult: {ok}/{len(CHECKS)} passed")
    return 0 if ok == len(CHECKS) else 1


if __name__ == "__main__":
    sys.exit(main())
