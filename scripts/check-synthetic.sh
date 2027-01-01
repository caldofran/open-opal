#!/bin/bash
# Swift and system frameworks only. Safe before bootstrap or XcodeGen.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/openopal-synthetic.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

xcrun swiftc -swift-version 6 -target arm64-apple-macosx14.0 -parse-as-library \
    "$ROOT"/tools/VideoFixtures/*.swift \
    "$ROOT/Tests/SyntheticFrameTests.swift" -o "$WORK/synthetic"
"$WORK/synthetic"
