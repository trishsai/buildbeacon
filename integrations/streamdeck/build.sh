#!/bin/bash
# Copy the shared key face into the plugin, check it with Elgato's validator and pack it into ../../dist.
# Stages under ~/Library/Caches so exFAT `._` sidecars never end up in the package.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
NAME=com.sleevetug.deck.sdPlugin
PLUGIN="$HERE/$NAME"
STAGE="${SLEEVETUG_BUILD_DIR:-$HOME/Library/Caches/SleevetugBuild}/streamdeck"

cp -X "$ROOT/app/Sources/Sleevetug/Resources/deck/keyface.js" "$PLUGIN/bin/keyface.js"
sips -z 256 256 "$ROOT/brand/AppIcon-1024.png" --out "$PLUGIN/imgs/plugin.png" >/dev/null
sips -z 512 512 "$ROOT/brand/AppIcon-1024.png" --out "$PLUGIN/imgs/plugin@2x.png" >/dev/null

rm -rf "$STAGE"
mkdir -p "$STAGE/$NAME"/{bin,imgs,ui}
(cd "$PLUGIN" && find . -type f ! -name '._*' ! -name .gitignore ! -name .DS_Store) | while read -r f; do cp -X "$PLUGIN/$f" "$STAGE/$NAME/$f"; done

npx -y @elgato/cli@latest validate "$STAGE/$NAME"
mkdir -p "$ROOT/dist"
npx -y @elgato/cli@latest pack "$STAGE/$NAME" --output "$STAGE" --force
cp -X "$STAGE/com.sleevetug.deck.streamDeckPlugin" "$ROOT/dist/"
rm -f "$ROOT/dist/._com.sleevetug.deck.streamDeckPlugin"
echo "plugin: $ROOT/dist/com.sleevetug.deck.streamDeckPlugin"
