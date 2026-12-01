#!/usr/bin/env bash
# Tests for scripts/release-lib.sh. No network, no real Keychain, no real gh:
# security, xcrun and gh are stubs on PATH, and every case runs in its own
# mktemp directory with its own git repo.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
LIB="$HERE/../release-lib.sh"
FIXTURE="$HERE/fixtures/appcast.xml"

export PATH="$HERE/stubs:$PATH"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

PASS=0
FAIL=0
WORK=""
TMPROOT="$(mktemp -d)"
trap 'rm -rf "$TMPROOT"' EXIT

ok() { PASS=$((PASS + 1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $1${2:+: $2}"; }

assert_eq() { # label expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected '$2', got '$3'"; fi
}

assert_fails() { # label stderr-pattern command...
  local label="$1" pattern="$2" err rc=0
  shift 2
  err=$("$@" 2>&1 >/dev/null) || rc=$?
  if [ "$rc" -eq 0 ]; then
    bad "$label" "expected failure, command succeeded"
  elif ! printf '%s' "$err" | grep -q "release: .*$pattern"; then
    bad "$label" "stderr '$err' lacks 'release: ...$pattern'"
  else
    ok "$label"
  fi
}

assert_ok() { # label command...
  local label="$1" err rc=0
  shift
  err=$("$@" 2>&1 >/dev/null) || rc=$?
  if [ "$rc" -eq 0 ]; then ok "$label"; else bad "$label" "failed: $err"; fi
}

new_case() { # makes $WORK: a clean git repo on main pushed to a bare origin, notes, and a git site repo
  WORK="$(mktemp -d "$TMPROOT/case.XXXXXX")"
  mkdir -p "$WORK/app" "$WORK/site-repo/site" "$WORK/app/release-notes"
  touch "$WORK/site-repo/site/index.html"
  cp "$FIXTURE" "$WORK/site-repo/site/appcast.xml"
  echo '<p>English</p>' > "$WORK/app/release-notes/0.0.3.en.html"
  echo '<p>Polski</p>' > "$WORK/app/release-notes/0.0.3.pl.html"
  echo x > "$WORK/app/file.txt"
  (
    cd "$WORK/app"
    git init -q -b main
    git config user.name Test
    git config user.email test@example.invalid
    git add -A
    git commit -q -m init
    git init -q --bare "$WORK/origin.git"
    git remote add origin "$WORK/origin.git"
    git push -q origin main
  )
  (
    cd "$WORK/site-repo"
    git init -q -b master
    git config user.name Test
    git config user.email test@example.invalid
    git add -A
    git commit -q -m init
  )
}

items_of() { # print the lines of every <item> block, in order
  awk '/<item>/ {on=1} on {print} /<\/item>/ {on=0}' "$1"
}

# shellcheck source=../release-lib.sh
source "$LIB"

# stub defaults: no release exists, no identity, notary fails
export STUB_GH_EXIT=1 STUB_SECURITY_OUT="" STUB_XCRUN_EXIT=1

# --- max_appcast_build
new_case
assert_eq "max_appcast_build: missing file is 0" "0" "$(max_appcast_build "$WORK/nope.xml")"
assert_eq "max_appcast_build: fixture is 7" "7" "$(max_appcast_build "$FIXTURE")"

echo '<rss><channel><item>' > "$TMPROOT/corrupt.xml"
assert_fails "max_appcast_build: corrupt appcast fails" "not well-formed" max_appcast_build "$TMPROOT/corrupt.xml"
new_case
cat > "$WORK/empty.xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>LastByte</title>
  </channel>
</rss>
XML
assert_eq "max_appcast_build: empty channel is 0" "0" "$(max_appcast_build "$WORK/empty.xml")"
mkdir "$WORK/noxml"
for t in sh cat dirname grep; do ln -s "$(command -v $t)" "$WORK/noxml/$t"; done
SAVED_PATH="$PATH"
PATH="$WORK/noxml"
assert_fails "max_appcast_build: missing xmllint fails" "xmllint not found" max_appcast_build "$FIXTURE"
PATH="$SAVED_PATH"

# --- insert_appcast_item
new_case
ITEM="$WORK/item.xml"
appcast_item 0.0.3 8 https://example.invalid/LastByte-0.0.3.zip 3000 c2lnMw== "$WORK/app/release-notes" > "$ITEM"
new="$WORK/fresh/appcast.xml"
insert_appcast_item "$new" "$ITEM"
if xmllint --noout "$new" 2>/dev/null; then ok "insert: missing file gives a parseable feed"; else bad "insert: missing file gives a parseable feed"; fi
assert_eq "insert: missing file has one item" "1" "$(grep -c '<item>' "$new")"
assert_eq "insert: missing file highest build" "8" "$(max_appcast_build "$new")"

cp "$FIXTURE" "$WORK/appcast.xml"
insert_appcast_item "$WORK/appcast.xml" "$ITEM"
if xmllint --noout "$WORK/appcast.xml" 2>/dev/null; then ok "insert: fixture stays parseable"; else bad "insert: fixture stays parseable"; fi
first_build=$(xmllint --xpath "string((//item)[1]/*[local-name()='version'])" "$WORK/appcast.xml")
assert_eq "insert: new item comes first" "8" "$first_build"
items_of "$WORK/appcast.xml" | sed '1,/<\/item>/d' > "$WORK/after.txt"
items_of "$FIXTURE" > "$WORK/before.txt"
if diff "$WORK/before.txt" "$WORK/after.txt" >/dev/null; then ok "insert: earlier items unchanged"; else bad "insert: earlier items unchanged"; fi

# --- build_appcast_copy
cp "$FIXTURE" "$WORK/orig.xml"
build_appcast_copy "$WORK/orig.xml" "$ITEM" "$WORK/copy.xml"
assert_eq "build_appcast_copy: copy has the new build" "8" "$(max_appcast_build "$WORK/copy.xml")"
if cmp -s "$FIXTURE" "$WORK/orig.xml"; then ok "build_appcast_copy: original untouched"; else bad "build_appcast_copy: original untouched"; fi
assert_fails "build_appcast_copy: corrupt result refused" "not well-formed" build_appcast_copy "$TMPROOT/corrupt.xml" "$ITEM" "$WORK/bad.xml"

# --- appcast_item
item_xml="$(cat "$ITEM")"
case "$item_xml" in
  *'xml:lang="pl"><![CDATA[<p>Polski</p>]]>'*'xml:lang="en"><![CDATA[<p>English</p>]]>'*) ok "appcast_item: pl and en descriptions in CDATA" ;;
  *) bad "appcast_item: pl and en descriptions in CDATA" ;;
esac
case "$item_xml" in
  *'<sparkle:minimumSystemVersion>15.0<'*'length="3000"'*'sparkle:edSignature="c2lnMw=="'*) ok "appcast_item: minimum system, length, signature" ;;
  *) bad "appcast_item: minimum system, length, signature" ;;
esac
pub=$(printf '%s' "$item_xml" | sed -n 's/.*<pubDate>\(.*\)<\/pubDate>.*/\1/p')
if printf '%s' "$pub" | grep -Eq '^[A-Z][a-z]{2}, [0-9]{2} [A-Z][a-z]{2} [0-9]{4} [0-9:]{8} \+0000$'; then ok "appcast_item: pubDate is RFC 822"; else bad "appcast_item: pubDate is RFC 822" "$pub"; fi
echo '<p>bad ]]> notes</p>' > "$WORK/app/release-notes/0.0.3.en.html"
assert_fails "appcast_item: notes containing ]]> are refused" "CDATA" appcast_item 0.0.3 8 u 1 s "$WORK/app/release-notes"

# --- preflight_release
run_pf() { (cd "$WORK/app" && preflight_release "${1:-0.0.3}" "${2:-8}" "$WORK/app/release-notes" "${3:-$WORK/site-repo}"); }

new_case
assert_ok "preflight_release: clean main passes" run_pf

new_case; echo dirty >> "$WORK/app/file.txt"
assert_fails "preflight_release: dirty tree" "not clean" run_pf

new_case; (cd "$WORK/app" && git checkout -q -b topic)
assert_fails "preflight_release: branch other than main" "must be on main" run_pf

new_case; (cd "$WORK/app" && git tag v0.0.3)
assert_fails "preflight_release: existing tag" "tag v0.0.3" run_pf

new_case; STUB_GH_EXIT=0 assert_fails "preflight_release: existing GitHub release" "GitHub release" run_pf

new_case
assert_fails "preflight_release: build equal to the highest" "must be greater" run_pf 0.0.3 7
assert_fails "preflight_release: build below the highest" "must be greater" run_pf 0.0.3 5

new_case; rm "$WORK/app/release-notes/0.0.3.pl.html"; (cd "$WORK/app" && git add -A && git commit -q -m "drop notes" && git push -q origin main)
assert_fails "preflight_release: missing notes" "missing release notes" run_pf

new_case
assert_ok "preflight_release: HEAD equal to origin/main passes" run_pf

new_case; (cd "$WORK/app" && echo more >> file.txt && git commit -q -am ahead)
assert_fails "preflight_release: HEAD ahead of origin/main" "push main first" run_pf

new_case; (cd "$WORK/app" && git remote remove origin)
assert_fails "preflight_release: no origin to compare with" "origin" run_pf

new_case; STUB_GH_AUTH_EXIT=1 assert_fails "preflight_release: gh not signed in" "gh auth" run_pf

new_case
mkdir "$WORK/nogh"
for t in sh cat dirname grep git; do ln -s "$(command -v $t)" "$WORK/nogh/$t"; done
SAVED_PATH="$PATH"; PATH="$WORK/nogh"
assert_fails "preflight_release: gh missing" "gh not found" run_pf
PATH="$SAVED_PATH"

new_case; echo '<!-- edit -->' >> "$WORK/site-repo/site/appcast.xml"
assert_fails "preflight_release: modified appcast in the site checkout" "appcast.xml has uncommitted" run_pf

new_case; rm -rf "$WORK/site-repo"; mkdir "$WORK/site-repo"
assert_fails "preflight_release: empty site repo" "website checkout" run_pf

new_case; rm "$WORK/site-repo/site/index.html"
assert_fails "preflight_release: site repo without site/index.html" "site/index.html" run_pf

new_case; echo '<rss><channel><item>' > "$WORK/site-repo/site/appcast.xml"; (cd "$WORK/site-repo" && git commit -q -am corrupt)
assert_fails "preflight_release: corrupt appcast stops" "not well-formed" run_pf 0.0.3 99

new_case; (cd "$WORK/site-repo" && git rm -q site/appcast.xml && git commit -q -m drop)
assert_ok "preflight_release: missing appcast counts as no builds" run_pf 0.0.3 1

# --- preflight_signing_key
mkplist() { # file key
  printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>SUPublicEDKey</key><string>%s</string></dict></plist>\n' "$2" > "$1"
}
mkkeys() { # file output exit
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\nexit %s\n' "$2" "$3" > "$1"
  chmod +x "$1"
}
new_case
mkplist "$WORK/Info.plist" "KEYAAA="
mkkeys "$WORK/keys-same" "KEYAAA=" 0
mkkeys "$WORK/keys-other" "KEYBBB=" 0
mkkeys "$WORK/keys-fail" "" 1
assert_ok "preflight_signing_key: matching key passes" preflight_signing_key "$WORK/keys-same" "$WORK/Info.plist"
assert_fails "preflight_signing_key: different key stops" "does not match" preflight_signing_key "$WORK/keys-other" "$WORK/Info.plist"
assert_fails "preflight_signing_key: no key in the Keychain stops" "generate_keys -p" preflight_signing_key "$WORK/keys-fail" "$WORK/Info.plist"
assert_fails "preflight_signing_key: missing tool stops" "generate_keys" preflight_signing_key "$WORK/nope" "$WORK/Info.plist"
echo '<plist version="1.0"><dict/></plist>' > "$WORK/Empty.plist"
assert_fails "preflight_signing_key: no SUPublicEDKey in Info.plist" "SUPublicEDKey" preflight_signing_key "$WORK/keys-same" "$WORK/Empty.plist"

# --- preflight_local
new_case
assert_ok "preflight_local: notes present" preflight_local 0.0.3 "$WORK/app/release-notes"
assert_fails "preflight_local: notes missing" "missing release notes" preflight_local 0.0.9 "$WORK/app/release-notes"

# --- release_mode
ID='  1) ABCDEF "Developer ID Application: Test (TEAM123456)"'
assert_eq "release_mode: no identity is local" "local" "$(STUB_SECURITY_OUT='     0 valid identities found' STUB_XCRUN_EXIT=0 release_mode)"
assert_eq "release_mode: identity but failing notary is local" "local" "$(STUB_SECURITY_OUT="$ID" STUB_XCRUN_EXIT=1 release_mode)"
assert_eq "release_mode: identity and notary is release" "release" "$(STUB_SECURITY_OUT="$ID" STUB_XCRUN_EXIT=0 release_mode)"
assert_eq "release_mode: --local forces local" "local" "$(STUB_SECURITY_OUT="$ID" STUB_XCRUN_EXIT=0 release_mode --local)"

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
