#!/bin/bash
# Builds everything a GitHub Release needs into dist/: the app, the Stream Deck plugin, and their checksums.
#
#   scripts/release.sh             build, then checksum
#   scripts/release.sh --no-build  checksum what is already in dist/
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ "${1:-}" != "--no-build" ]; then
  "$ROOT/app/scripts/build-app.sh"
  "$ROOT/integrations/streamdeck/build.sh"
fi
cd "$ROOT/dist"
for f in Sleevetug.zip com.sleevetug.deck.streamDeckPlugin; do
  [ -f "$f" ] || { echo "missing dist/$f" >&2; exit 1; }
  shasum -a 256 "$f" | tee "$f.sha256"
done
