#!/bin/bash
# Build BuildBeacon.app (universal if the toolchain allows), ad-hoc sign it, zip to ../dist.
# Everything is assembled under ~/Library/Caches because the source volume may be exFAT.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CACHE="${BUILDBEACON_BUILD_DIR:-$HOME/Library/Caches/BuildBeaconBuild}"
DIST="$ROOT/../dist"
VERSION="$(sed -n 's/.*static let string = "\(.*\)".*/\1/p' "$ROOT/Sources/BeaconCore/Models.swift")"

args=(--package-path "$ROOT" --scratch-path "$CACHE/release" -c release)
if swift build "${args[@]}" --arch arm64 --arch x86_64; then
  args+=(--arch arm64 --arch x86_64)
else
  echo "warning: universal build failed; building for this machine only" >&2
  swift build "${args[@]}"
fi
BIN="$(swift build "${args[@]}" --show-bin-path)"

APP="$CACHE/stage/BuildBeacon.app"
rm -rf "$CACHE/stage"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$BIN/BuildBeacon" "$APP/Contents/MacOS/BuildBeacon"
cp "$BIN/beacon" "$APP/Contents/Helpers/beacon"
# SwiftPM resource bundles, if the UI adds any.
find "$BIN" -maxdepth 1 -name '*.bundle' ! -name '*Tests*' -exec cp -R {} "$APP/Contents/Resources/" \;

ICON_KEY=""
if [ -f "$ROOT/../brand/AppIcon.icns" ]; then
  cp "$ROOT/../brand/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
else
  echo "note: ../brand/AppIcon.icns not found; bundling without an icon" >&2
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.buildbeacon.app</string>
  <key>CFBundleName</key><string>BuildBeacon</string>
  <key>CFBundleDisplayName</key><string>BuildBeacon</string>
  <key>CFBundleExecutable</key><string>BuildBeacon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>BuildBeacon selects the Terminal or iTerm2 tab where a run is happening when you ask to go back to it.</string>
  ${ICON_KEY}
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

find "$CACHE/stage" -name '._*' -delete
xattr -cr "$APP"
codesign --force --sign - "$APP/Contents/Helpers/beacon"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"

mkdir -p "$DIST"
ditto -c -k --norsrc --keepParent "$APP" "$CACHE/stage/BuildBeacon.zip"
cp -X "$CACHE/stage/BuildBeacon.zip" "$DIST/BuildBeacon.zip"
rm -f "$DIST/._BuildBeacon.zip"
echo "app: $APP"
echo "zip: $(cd "$DIST" && pwd)/BuildBeacon.zip"
lipo -archs "$APP/Contents/MacOS/BuildBeacon"
