#!/bin/bash
# Build Sleevetug.app (universal if the toolchain allows), ad-hoc sign it, zip to ../dist.
# Everything is assembled under ~/Library/Caches because the source volume may be exFAT.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CACHE="${SLEEVETUG_BUILD_DIR:-$HOME/Library/Caches/SleevetugBuild}"
DIST="$ROOT/../dist"
VERSION="$(sed -n 's/.*static let string = "\(.*\)".*/\1/p' "$ROOT/Sources/TugCore/Models.swift")"

args=(--package-path "$ROOT" --scratch-path "$CACHE/release" -c release)
if swift build "${args[@]}" --arch arm64 --arch x86_64; then
  args+=(--arch arm64 --arch x86_64)
else
  echo "warning: universal build failed; building for this machine only" >&2
  swift build "${args[@]}"
fi
BIN="$(swift build "${args[@]}" --show-bin-path)"

APP="$CACHE/stage/Sleevetug.app"
rm -rf "$CACHE/stage"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources/deck"
cp "$BIN/Sleevetug" "$APP/Contents/MacOS/Sleevetug"
cp "$BIN/tug" "$APP/Contents/Helpers/tug"
# The deck page, straight from source (exFAT `._` sidecars stay behind).
for f in "$ROOT"/Sources/Sleevetug/Resources/deck/*; do cp -X "$f" "$APP/Contents/Resources/deck/"; done

ICON_KEY=""
if [ -f "$ROOT/../brand/AppIcon.icns" ]; then
  cp -X "$ROOT/../brand/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
else
  echo "note: ../brand/AppIcon.icns not found; bundling without an icon" >&2
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.sleevetug.app</string>
  <key>CFBundleName</key><string>Sleevetug</string>
  <key>CFBundleDisplayName</key><string>Sleevetug</string>
  <key>CFBundleExecutable</key><string>Sleevetug</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>com.sleevetug.app</string>
    <key>CFBundleURLSchemes</key><array><string>sleevetug</string></array>
  </dict></array>
  <key>NSAppleEventsUsageDescription</key><string>Sleevetug selects the Terminal or iTerm2 tab where a run is happening when you ask to go back to it.</string>
  <key>NSLocalNetworkUsageDescription</key><string>Only if you switch on the deck for other devices: your phone or tablet connects to this Mac.</string>
  ${ICON_KEY}
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

find "$CACHE/stage" -name '._*' -delete
xattr -cr "$APP"
codesign --force --sign - "$APP/Contents/Helpers/tug"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"

mkdir -p "$DIST"
ditto -c -k --norsrc --keepParent "$APP" "$CACHE/stage/Sleevetug.zip"
cp -X "$CACHE/stage/Sleevetug.zip" "$DIST/Sleevetug.zip"
rm -f "$DIST/._Sleevetug.zip"
echo "app: $APP"
echo "zip: $(cd "$DIST" && pwd)/Sleevetug.zip"
lipo -archs "$APP/Contents/MacOS/Sleevetug"
