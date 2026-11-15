#!/bin/bash
# Builds the app, then writes the checksum files and the size and SHA-256 the website shows.
#
#   scripts/release.sh            build, then checksum
#   scripts/release.sh --no-build checksum the zip already in dist/
#
# Upload dist/BuildBeacon.zip and dist/BuildBeacon.zip.sha256 to the GitHub Release.
# The website's download button points at that release asset.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ "${1:-}" = "--no-build" ] || "$ROOT/app/scripts/build-app.sh"

ZIP="$ROOT/dist/BuildBeacon.zip"
[ -f "$ZIP" ] || { echo "missing $ZIP" >&2; exit 1; }
SUM="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
printf '%s  BuildBeacon.zip\n' "$SUM" > "$ROOT/dist/BuildBeacon.zip.sha256"

python3 - "$ZIP" "$SUM" "$ROOT/site/data.js" <<'P'
import os, re, sys
zip_path, digest, data = sys.argv[1:4]
size = os.path.getsize(zip_path) / 1e6
s = open(data).read()
s, n = re.subn(r"size: '[^']*', sha: '[^']*'", f"size: 'The download is {size:.1f} MB.', sha: 'SHA-256 {digest}'", s)
if n != 1: sys.exit("could not update BUILD in site/data.js")
open(data, "w").write(s)
P
echo "SHA-256 $SUM"
ls -l "$ROOT/dist"
