#!/usr/bin/env bash
# Writes a file of RANDOM bytes (zeros may be deduplicated by iCloud) and moves it
# into iCloud Drive/LastByteSpike/. This uploads real data to your iCloud account.
#   ./make-test-file.sh            -> 2048 MB file with a timestamped name
#   ./make-test-file.sh NAME 512   -> custom name and size in MB
set -euo pipefail

name="${1:-spike-$(date +%H%M%S).bin}"
size_mb="${2:-2048}"
dest="$HOME/Library/Mobile Documents/com~apple~CloudDocs/LastByteSpike"
tmp="$(mktemp -d)"

echo "Writing ${size_mb} MB of random data to $tmp/$name …"
head -c "$((size_mb * 1024 * 1024))" /dev/urandom > "$tmp/$name"
mkdir -p "$dest"
mv "$tmp/$name" "$dest/$name"
rmdir "$tmp"
echo "Moved into iCloud Drive: $dest/$name"
