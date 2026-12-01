#!/usr/bin/env bash
# Writes spike 002's test files (RANDOM bytes, since iCloud may deduplicate zeros) and moves them,
# as one folder, into iCloud Drive/LastByteSpike002/. This uploads about 2 GiB to your iCloud account.
#   ./make-test-files.sh        -> into iCloud Drive
#   ./make-test-files.sh DIR    -> into DIR instead, to upload at icloud.com if eviction is refused
#
#   run-a/a-1gib.bin               1024 MiB   run A
#   run-b/b-01.bin … b-20.bin      20 × 50 MiB  run B
#   scan-probe.bin                 50 MiB     the scan's 1-byte read
set -euo pipefail

dest="${1:-$HOME/Library/Mobile Documents/com~apple~CloudDocs/LastByteSpike002}"
if [ -e "$dest" ]; then
  echo "$dest already exists. Delete it first." >&2
  exit 1
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/run-a" "$tmp/run-b"

write() { head -c "$(($2 * 1024 * 1024))" /dev/urandom > "$tmp/$1"; }

echo "Writing random test files in $tmp …"
write run-a/a-1gib.bin 1024
for i in $(seq -w 1 20); do write "run-b/b-$i.bin" 50; done
write scan-probe.bin 50

mkdir -p "$(dirname "$dest")"
mv "$tmp" "$dest"
echo "Moved into place: $dest"
find "$dest" -type f | sort
