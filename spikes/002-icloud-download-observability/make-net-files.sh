#!/usr/bin/env bash
# Writes a fresh set of RANDOM test files OUTSIDE iCloud Drive, to upload at icloud.com.
# Files that this Mac never held can't come from a local cache, so downloading them uses the network.
# (Run A on evicted files that this Mac had just uploaded finished 1 GiB in about 1.8 s.)
#   ./make-net-files.sh            -> ~/LastByteSpike002-upload/net/
#   ./make-net-files.sh DIR        -> DIR/net/
#
#   net/run-a/a-1gib.bin              1024 MiB      run A: Download Now on one file
#   net/run-b/b-01.bin … b-20.bin     20 × 50 MiB   run B: Download Now on the folder
#   net/run-c/c-01.bin … c-20.bin     20 × 50 MiB   run C: Keep Downloaded on the folder
set -euo pipefail

dest="${1:-$HOME/LastByteSpike002-upload}/net"
if [ -e "$dest" ]; then
  echo "$dest already exists. Delete it first." >&2
  exit 1
fi
mkdir -p "$dest/run-a" "$dest/run-b" "$dest/run-c"

write() { head -c "$(($2 * 1024 * 1024))" /dev/urandom > "$dest/$1"; }

echo "Writing random test files in $dest …"
write run-a/a-1gib.bin 1024
for i in $(seq -w 1 20); do
  write "run-b/b-$i.bin" 50
  write "run-c/c-$i.bin" 50
done
du -sh "$dest"/*
