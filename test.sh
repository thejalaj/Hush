#!/bin/bash
# Checks the mute rules with pretend microphones.
set -euo pipefail
cd "$(dirname "$0")"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
swiftc -swift-version 5 -parse-as-library Sources/MuteKeeper.swift Sources/Version.swift Tests/KeeperTests.swift -o "$OUT/tests"
"$OUT/tests"
