#!/usr/bin/env bash
# Compile production sources together with scripts/tests/main.swift and run assertions.
# Unlike the old verify_roadmap.swift, this breaks when production logic changes.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT_DIR/Apple Operation System Manage/Apple Operation System Manage"
OUT_DIR="$ROOT_DIR/.tmp/tests"
mkdir -p "$OUT_DIR"

xcrun swiftc \
  -swift-version 5 \
  -default-isolation MainActor \
  -o "$OUT_DIR/roadmap-tests" \
  "$SRC/Models/SeriesIdentity.swift" \
  "$SRC/Models/ReleaseChannel.swift" \
  "$SRC/Services/Formatters.swift" \
  "$SRC/Services/RoadmapSeriesBuilder.swift" \
  "$ROOT_DIR/scripts/tests/main.swift"

"$OUT_DIR/roadmap-tests"
