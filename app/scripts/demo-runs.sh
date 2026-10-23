#!/bin/bash
# Real commands in real temporary projects: one passes, one really fails to compile, one keeps running.
set -euo pipefail
CACHE="${BUILDBEACON_BUILD_DIR:-$HOME/Library/Caches/BuildBeaconBuild}"
BEACON="${BEACON:-}"
for c in "$CACHE/stage/BuildBeacon.app/Contents/Helpers/beacon" "$CACHE/debug/beacon" "$HOME/.local/bin/beacon"; do
  [ -z "$BEACON" ] && [ -x "$c" ] && BEACON="$c"
done
[ -x "$BEACON" ] || { echo "beacon not found; run scripts/build-app.sh first" >&2; exit 1; }

DEMO="$(mktemp -d "${TMPDIR:-/tmp}/beacon-demo.XXXXXX")"
for p in web-shop parser data-sync; do mkdir -p "$DEMO/$p"; git -C "$DEMO/$p" init -q; done

cat > "$DEMO/web-shop/test.sh" <<'T'
total=$(awk 'BEGIN { print 3 * 4 }'); [ "$total" = 12 ] && echo "ok cart total"
[ "$(printf 'b\na\n' | sort | head -1)" = a ] && echo "ok sort order"
echo "2 tests passed"
T
cat > "$DEMO/parser/main.c" <<'T'
#include <stdio.h>
int main(void) {
    int count = 0
    printf("%d\n", count);
    return 0;
}
T
cat > "$DEMO/data-sync/sync.sh" <<'T'
n=0
while [ $n -lt 600 ]; do n=$((n+1)); echo "checked file $n of 600"; sleep 1; done
T

(cd "$DEMO/web-shop" && "$BEACON" run --label "unit tests" -- sh test.sh)
(cd "$DEMO/parser" && "$BEACON" run --label "build" -- cc -Wall -o parser main.c) || true
(cd "$DEMO/data-sync" && nohup "$BEACON" run --headless --label "nightly sync" -- sh sync.sh >/dev/null 2>&1 &)
sleep 1
"$BEACON" list
echo
echo "Demo projects: $DEMO   (stop the long one with: $BEACON stop <id>)"
