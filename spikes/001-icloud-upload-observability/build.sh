#!/usr/bin/env bash
# Builds both spike variants into spike/build/ and signs them for local use (ad-hoc).
#   build/LastByteSpike-unsandboxed.app   Hardened Runtime only
#   build/LastByteSpike-sandboxed.app     App Sandbox + user-selected read-only + app-scoped bookmarks
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
bin="$(swift build -c release --show-bin-path)/LastByteSpike"

for variant in unsandboxed sandboxed; do
  app="build/LastByteSpike-$variant.app"
  mkdir -p "$app/Contents/MacOS"
  cp -f "$bin" "$app/Contents/MacOS/LastByteSpike"
  sed "s/__VARIANT__/$variant/g" Info.plist.template > "$app/Contents/Info.plist"
  codesign --force --sign - --options runtime --entitlements "$variant.entitlements" "$app"
  echo "built $app"
done
