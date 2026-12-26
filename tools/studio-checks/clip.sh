#!/bin/sh
# clip.sh <name> [recording id]: the newest clip Studio recorded (or that one), as recordings/<name>.mp4 in 720p (not in git).
# Studio now and then writes a file that ends before its own log says it does: then this says SHORT (film it again).
cd "$(dirname "$0")/../.." || exit 1
from="$HOME/Library/Roblox/tmp-capture-storage/mcp"
if [ -n "$2" ]; then clip=$(ls "$from"/*/"$2.mp4"); else clip=$(ls -t "$from"/*/*.mp4 | head -1); fi
mkdir -p recordings
out="recordings/$1.mp4"
avconvert --preset Preset1280x720 --source "$clip" --output "$out" --replace >/dev/null 2>&1
got=$(avmediainfo "$out" | awk '/^Duration/ { print int($2 + 0.5); exit }')
meant=$(sed -E 's/.*"duration_seconds":([0-9.]+).*/\1/' "$(dirname "$clip")/manifest.json" | awk '{ print int($1 + 0.5) }')
[ "$got" -lt "$((meant - 1))" ] && printf 'SHORT: '
echo "$out, $got of $meant s, $(($(stat -f %z "$out") / 1000000)) MB"
