#!/bin/bash
# Build, sign, notarize and package LastByte, then stage the appcast entry and
# a draft GitHub release.
#
# Usage: LASTBYTE_SITE_REPO=<website checkout> scripts/release.sh [--local]
#
# Without a Developer ID identity and the notary profile it runs in local mode:
# ad hoc signed, nothing notarized, nothing staged. It never pushes, never
# commits in the website repo and never publishes the draft release.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"
# shellcheck source=release-lib.sh
. scripts/release-lib.sh

NOTES_DIR="release-notes"
DERIVED="build/DerivedData"
OUT="build/release"
ARCHIVE="$OUT/LastByte.xcarchive"
SPARKLE_BIN="$DERIVED/SourcePackages/artifacts/sparkle/Sparkle/bin"

die() { release_fail "$*" || true; exit 1; }

# 1. Mode first, then the matching preflight.
MODE=$(release_mode "$@")
echo "release: mode is $MODE"

xcodebuild -resolvePackageDependencies -scheme LastByte -derivedDataPath "$DERIVED" >/dev/null

SETTINGS=$(xcodebuild -showBuildSettings -scheme LastByte -configuration Release -derivedDataPath "$DERIVED" 2>/dev/null)
VERSION=$(printf '%s\n' "$SETTINGS" | awk -F' = ' '$1 ~ /^ *MARKETING_VERSION$/ {print $2; exit}')
BUILD=$(printf '%s\n' "$SETTINGS" | awk -F' = ' '$1 ~ /^ *CURRENT_PROJECT_VERSION$/ {print $2; exit}')
[ -n "$VERSION" ] && [ -n "$BUILD" ] || die "could not read the version and build from the build settings"
echo "release: LastByte $VERSION ($BUILD)"

if [ "$MODE" = release ]; then
  [ -n "${LASTBYTE_SITE_REPO:-}" ] || die "LASTBYTE_SITE_REPO is not set (point it at the website checkout)"
  preflight_release "$VERSION" "$BUILD" "$NOTES_DIR" "$LASTBYTE_SITE_REPO" || exit 1
else
  preflight_local "$VERSION" "$NOTES_DIR" || exit 1
fi

[ -x "$SPARKLE_BIN/sign_update" ] || die "Sparkle's sign_update not found in $SPARKLE_BIN"

rm -rf "$OUT"
mkdir -p "$OUT"

# 2. Build.
if [ "$MODE" = release ]; then
  xcodebuild archive -quiet -destination "generic/platform=macOS" -scheme LastByte -configuration Release \
    -derivedDataPath "$DERIVED" -archivePath "$ARCHIVE"
else
  xcodebuild archive -quiet -destination "generic/platform=macOS" -scheme LastByte -configuration Release \
    -derivedDataPath "$DERIVED" -archivePath "$ARCHIVE" \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
fi

# 3. Sign.
if [ "$MODE" = release ]; then
  xcodebuild -exportArchive -archivePath "$ARCHIVE" \
    -exportOptionsPlist scripts/ExportOptions.plist -exportPath "$OUT/export"
  APP="$OUT/export/LastByte.app"
  ZIP="$OUT/LastByte-$VERSION.zip"
else
  mkdir -p "$OUT/export"
  ditto "$ARCHIVE/Products/Applications/LastByte.app" "$OUT/export/LastByte.app"
  APP="$OUT/export/LastByte.app"
  ZIP="$OUT/LastByte-$VERSION-local.zip"
fi
[ -d "$APP" ] || die "no app at $APP"
codesign --verify --deep --strict "$APP"

# 4. Notarize (release mode only), or stop (local mode).
if [ "$MODE" = release ]; then
  ditto -c -k --keepParent "$APP" "$ZIP"
  xcrun notarytool submit "$ZIP" --keychain-profile "$RELEASE_NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  spctl --assess -vv "$APP"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
else
  ditto -c -k --keepParent "$APP" "$ZIP"
  echo
  echo "release: local build done: $ZIP"
  echo "release: missing for release mode:"
  if ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Developer ID Application"; then
    echo "  - a \"Developer ID Application\" signing identity in the login Keychain"
  fi
  if ! xcrun notarytool history --keychain-profile "$RELEASE_NOTARY_PROFILE" >/dev/null 2>&1; then
    echo "  - the notary profile \"$RELEASE_NOTARY_PROFILE\" (xcrun notarytool store-credentials)"
  fi
  if [ "${1:-}" = "--local" ]; then echo "  (--local forces local mode even when both are present)"; fi
  exit 0
fi

# 5. Appcast.
SIGN_OUT=$("$SPARKLE_BIN/sign_update" "$ZIP")
SIG=$(printf '%s\n' "$SIGN_OUT" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')
LENGTH=$(printf '%s\n' "$SIGN_OUT" | sed -n 's/.*length="\([0-9]*\)".*/\1/p')
[ -n "$SIG" ] && [ -n "$LENGTH" ] || die "could not read the signature and length from sign_update"

URL="https://github.com/$RELEASE_GH_REPO/releases/download/v$VERSION/LastByte-$VERSION.zip"
ITEM=$(mktemp "${TMPDIR:-/tmp}/lastbyte-item.XXXXXX")
trap 'rm -f "$ITEM"' EXIT
appcast_item "$VERSION" "$BUILD" "$URL" "$LENGTH" "$SIG" "$NOTES_DIR" > "$ITEM" || exit 1
insert_appcast_item "$LASTBYTE_SITE_REPO/site/appcast.xml" "$ITEM" || exit 1

# 6. Draft GitHub release.
gh release create "v$VERSION" --draft --repo "$RELEASE_GH_REPO" "$ZIP" \
  --notes-file "$NOTES_DIR/$VERSION.en.html" --title "LastByte $VERSION"

# 7. Publish order.
cat <<MSG

release: staged LastByte $VERSION. Publish in this order:
  1. Publish the draft GitHub release v$VERSION (a draft's file can't be downloaded).
  2. In the website repo, commit site/appcast.xml on a branch.
  3. Merge that branch and push master. That makes the update live.
MSG
