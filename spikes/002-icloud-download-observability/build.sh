#!/usr/bin/env bash
# Builds build/LastByteSpike002.app (unsandboxed, Hardened Runtime) and signs it ad-hoc for local use.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
bin="$(swift build -c release --show-bin-path)/LastByteSpike002"

app="build/LastByteSpike002.app"
mkdir -p "$app/Contents/MacOS"
cp -f "$bin" "$app/Contents/MacOS/LastByteSpike002"
cp -f Info.plist "$app/Contents/Info.plist"
codesign --force --sign - --options runtime --entitlements unsandboxed.entitlements "$app"
echo "built $app"
