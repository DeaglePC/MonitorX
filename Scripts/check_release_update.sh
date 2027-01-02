#!/bin/bash
# Pass --live to verify the published DMG and try an update in a temporary directory.
set -euo pipefail
cd "$(dirname "$0")/.."
CHECK="$(mktemp -d)"
trap 'rm -rf "$CHECK"' EXIT
swiftc -swift-version 5 Sources/MonitorX/App/{ReleaseUpdate,UpdateInstaller}.swift \
  Scripts/ReleaseUpdateCheck.swift -o "$CHECK/check"
"$CHECK/check" "$@"
