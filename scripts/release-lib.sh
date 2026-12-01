# Release helpers, sourced by scripts/release.sh and the tests.
# Functions only: sourcing this file has no side effects and leaves the
# caller's shell options alone. Needs bash 3.2 or newer and xmllint.
#
# Every function returns non-zero and prints "release: <reason>" to stderr on
# failure. They avoid relying on errexit, so they behave the same inside `if`.

RELEASE_GH_REPO="macprzepiora/lastbyte"
RELEASE_NOTARY_PROFILE="lastbyte-notary"
RELEASE_SPARKLE_NS="http://www.andymatuschak.org/xml-namespaces/sparkle"

release_fail() {
  echo "release: $*" >&2
  return 1
}

# max_appcast_build <appcast>
max_appcast_build() {
  local appcast="$1" out max=0 n
  if [ ! -f "$appcast" ]; then
    echo 0
    return 0
  fi
  if ! command -v xmllint >/dev/null 2>&1; then
    release_fail "xmllint not found, cannot read $appcast"
    return 1
  fi
  if ! xmllint --noout "$appcast" 2>/dev/null; then
    release_fail "$appcast is not well-formed XML"
    return 1
  fi
  # Well-formed now, so a failing xpath only means "no versions" (empty channel).
  out=$(xmllint --xpath "//*[local-name()='version' and namespace-uri()='$RELEASE_SPARKLE_NS']" "$appcast" 2>/dev/null) || out=""
  for n in $(printf '%s' "$out" | grep -o '>[0-9][0-9]*<' | tr -d '<>'); do
    if [ "$n" -gt "$max" ]; then
      max="$n"
    fi
  done
  echo "$max"
}

# preflight_local <version> <notes_dir>
preflight_local() {
  local version="$1" notes_dir="$2" lang
  for lang in en pl; do
    if [ ! -f "$notes_dir/$version.$lang.html" ]; then
      release_fail "missing release notes $notes_dir/$version.$lang.html"
      return 1
    fi
  done
  return 0
}

# preflight_release <version> <build> <notes_dir> <site_repo>
# Assumes release mode (the caller decides the mode first). Run it from the
# app repo's root.
preflight_release() {
  local version="$1" build="$2" notes_dir="$3" site_repo="$4" branch status max
  status=$(git status --porcelain 2>/dev/null) || { release_fail "cannot read git status"; return 1; }
  if [ -n "$status" ]; then
    release_fail "working tree is not clean"
    return 1
  fi
  branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null) || { release_fail "cannot read the current branch"; return 1; }
  if [ "$branch" != "main" ]; then
    release_fail "must be on main (on $branch)"
    return 1
  fi
  if ! git fetch -q origin main >/dev/null 2>&1; then
    release_fail "cannot fetch origin/main (is there an origin remote?)"
    return 1
  fi
  if [ "$(git rev-parse HEAD 2>/dev/null)" != "$(git rev-parse origin/main 2>/dev/null)" ]; then
    release_fail "HEAD is not origin/main: push main first (the release tag must land on a pushed commit)"
    return 1
  fi
  if git rev-parse -q --verify "refs/tags/v$version" >/dev/null 2>&1; then
    release_fail "tag v$version already exists"
    return 1
  fi
  if ! command -v gh >/dev/null 2>&1; then
    release_fail "gh not found (install the GitHub CLI)"
    return 1
  fi
  if ! gh auth status >/dev/null 2>&1; then
    release_fail "gh auth status failed (run gh auth login)"
    return 1
  fi
  # A draft release is invisible to the API's public listing but `gh release
  # view` finds it, so this also catches drafts. With gh signed in, a failure
  # here is taken to mean "no such release".
  if gh release view "v$version" --repo "$RELEASE_GH_REPO" >/dev/null 2>&1; then
    release_fail "GitHub release v$version already exists (maybe a draft)"
    return 1
  fi
  case "$build" in
    ''|*[!0-9]*) release_fail "build number '$build' is not an integer"; return 1 ;;
  esac
  if [ ! -f "$site_repo/site/index.html" ]; then
    release_fail "no website checkout at $site_repo (site/index.html is missing)"
    return 1
  fi
  status=$(git -C "$site_repo" status --porcelain -- site/appcast.xml 2>/dev/null) || { release_fail "cannot read git status of $site_repo"; return 1; }
  if [ -n "$status" ]; then
    release_fail "site/appcast.xml has uncommitted changes in $site_repo (commit or discard them first)"
    return 1
  fi
  max=$(max_appcast_build "$site_repo/site/appcast.xml") || return 1
  if [ "$build" -le "$max" ]; then
    release_fail "build $build must be greater than the appcast's highest build $max"
    return 1
  fi
  preflight_local "$version" "$notes_dir"
}

# preflight_signing_key <generate_keys> <info_plist>
# The EdDSA key in the Keychain must be the one the app was built to trust.
# Only ever runs `generate_keys -p`, which prints the existing public key.
preflight_signing_key() {
  local tool="$1" plist="$2" built keychain
  if [ ! -x "$tool" ]; then
    release_fail "Sparkle's generate_keys not found at $tool"
    return 1
  fi
  built=$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$plist" 2>/dev/null) || built=""
  if [ -z "$built" ]; then
    release_fail "no SUPublicEDKey in $plist"
    return 1
  fi
  keychain=$("$tool" -p 2>/dev/null) || keychain=""
  if [ -z "$keychain" ]; then
    release_fail "generate_keys -p printed no key (is the EdDSA key in the login Keychain?)"
    return 1
  fi
  if [ "$keychain" != "$built" ]; then
    release_fail "the Keychain's EdDSA public key does not match SUPublicEDKey in $plist; installed copies would reject updates"
    return 1
  fi
  return 0
}

# release_mode [--local]  prints "release" or "local"
release_mode() {
  local ids
  if [ "${1:-}" = "--local" ]; then
    echo local
    return 0
  fi
  ids=$(security find-identity -v -p codesigning 2>/dev/null) || ids=""
  case "$ids" in
    *"Developer ID Application"*) ;;
    *) echo local; return 0 ;;
  esac
  if xcrun notarytool history --keychain-profile "$RELEASE_NOTARY_PROFILE" >/dev/null 2>&1; then
    echo release
  else
    echo local
  fi
}

# appcast_item <version> <build> <url> <length> <ed_signature> <notes_dir>
# Sparkle picks the <description> whose xml:lang best matches the user's
# language (Sparkle/SUAppcast.m, bestNodeInNodes), so one per language.
appcast_item() {
  local version="$1" build="$2" url="$3" length="$4" sig="$5" notes_dir="$6" lang file html pubdate
  for lang in en pl; do
    file="$notes_dir/$version.$lang.html"
    if [ ! -f "$file" ]; then
      release_fail "missing release notes $file"
      return 1
    fi
    if grep -q ']]>' "$file"; then
      release_fail "$file contains ']]>', which would end the CDATA section"
      return 1
    fi
  done
  pubdate=$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')
  echo "    <item>"
  echo "      <title>Version $version</title>"
  echo "      <pubDate>$pubdate</pubDate>"
  echo "      <sparkle:version>$build</sparkle:version>"
  echo "      <sparkle:shortVersionString>$version</sparkle:shortVersionString>"
  echo "      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>"
  for lang in pl en; do
    html=$(cat "$notes_dir/$version.$lang.html")
    echo "      <description xml:lang=\"$lang\"><![CDATA[$html]]></description>"
  done
  echo "      <enclosure url=\"$url\" length=\"$length\" type=\"application/octet-stream\" sparkle:edSignature=\"$sig\"/>"
  echo "    </item>"
}

# insert_appcast_item <appcast> <item_file>
insert_appcast_item() {
  local appcast="$1" item_file="$2" tmp
  if [ ! -f "$item_file" ]; then
    release_fail "item file $item_file not found"
    return 1
  fi
  if [ ! -f "$appcast" ]; then
    mkdir -p "$(dirname "$appcast")" || return 1
    cat > "$appcast" <<'XML' || return 1
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>LastByte</title>
    <link>https://lastbyte.app/appcast.xml</link>
    <language>en</language>
  </channel>
</rss>
XML
  fi
  tmp="$appcast.tmp.$$"
  awk -v itemfile="$item_file" '
    function emit(   l) {
      while ((getline l < itemfile) > 0) print l
      close(itemfile)
      done = 1
    }
    !done && /^[ \t]*<item>/ { emit() }
    !done && /<\/channel>/ { emit() }
    { print }
  ' "$appcast" > "$tmp" || { rm -f "$tmp"; release_fail "could not write $appcast"; return 1; }
  mv "$tmp" "$appcast"
}

# build_appcast_copy <appcast> <item_file> <out_file>
# Writes the appcast with the new item into <out_file> and validates it,
# leaving <appcast> itself untouched.
build_appcast_copy() {
  local appcast="$1" item_file="$2" out="$3"
  rm -f "$out"
  if [ -f "$appcast" ]; then
    cp "$appcast" "$out" || { release_fail "could not copy $appcast"; return 1; }
  fi
  insert_appcast_item "$out" "$item_file" || return 1
  if ! xmllint --noout "$out" 2>/dev/null; then
    release_fail "the updated appcast is not well-formed XML"
    return 1
  fi
}
