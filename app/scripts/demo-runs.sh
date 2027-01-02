#!/bin/bash
# A believable set of runs in a throwaway SLEEVETUG_HOME. Every run really ran; demo/ is only copied.
#
#   demo-runs.sh [DIR]     build the demo in DIR (default: a new temp folder; about a minute)
#   demo-runs.sh ask DIR   an approval you can answer from the app or deck (the app must be running)
#   demo-runs.sh deck DIR  print the web deck's address (the app must be running)
#   demo-runs.sh stop DIR  end the background jobs
#
# TYPICAL=45 sets the running job's usual duration in seconds. TUG overrides the tug binary.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CACHE="${SLEEVETUG_BUILD_DIR:-$HOME/Library/Caches/SleevetugBuild}"
APP="$CACHE/stage/Sleevetug.app"
TUG="${TUG:-$APP/Contents/Helpers/tug}"
[ -x "$TUG" ] || { echo "tug not found at $TUG; run app/scripts/build-app.sh first" >&2; exit 1; }

# The runs should not claim to come from whatever terminal or editor built the demo.
unset __CFBundleIdentifier TERM_SESSION_ID ITERM_SESSION_ID TMUX TMUX_PANE
export TERM_PROGRAM=Apple_Terminal

mode=create
case "${1:-}" in ask|deck|stop) mode="$1"; shift; [ $# = 1 ] || { echo "usage: demo-runs.sh $mode DIR" >&2; exit 2; } ;; esac
DEMO="${1:-$(mktemp -d "${TMPDIR:-/tmp}/sleevetug-demo.XXXXXX")}"
mkdir -p "$DEMO"
DEMO="$(cd "$DEMO" && pwd -P)"
export SLEEVETUG_HOME="$DEMO/home"
WORK="$DEMO/work"

field() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$1" "$2"; }

case "$mode" in
deck)
  [ -f "$SLEEVETUG_HOME/deck.json" ] || { echo "the app is not running with SLEEVETUG_HOME=$SLEEVETUG_HOME" >&2; exit 1; }
  echo "http://127.0.0.1:$(field "$SLEEVETUG_HOME/deck.json" port)/#t=$(field "$SLEEVETUG_HOME/deck.json" token)"
  exit ;;
ask)
  [ -f "$SLEEVETUG_HOME/app.json" ] || { echo "start the app with SLEEVETUG_HOME=$SLEEVETUG_HOME first" >&2; exit 1; }
  python3 - "$SLEEVETUG_HOME/settings.json" <<'PY'
import json, sys
path = sys.argv[1]
settings = json.load(open(path))
settings.update(answerFromApp=True, claudeAnswerSeconds=120)
json.dump(settings, open(path, "w"), indent=2)
PY
  nohup python3 "$DEMO/agent.py" "$TUG" "$WORK/ledger" demo-ask "npm publish --dry-run" >>"$DEMO/agent.log" 2>&1 &
  echo $! >>"$DEMO/pids"
  echo "An approval is waiting for two minutes."
  exit ;;
stop)
  "$TUG" list --all --json | python3 -c 'import json,sys; [print(r["id"]) for r in json.load(sys.stdin) if r["state"] == "running" and r["kind"] == "command"]' |
    while read -r id; do "$TUG" stop "$id" || true; done
  [ -f "$DEMO/pids" ] && while read -r pid; do kill "$pid" 2>/dev/null || true; done <"$DEMO/pids"
  exit 0 ;;
esac

[ -e "$WORK" ] && { echo "$WORK already exists; choose an empty folder" >&2; exit 1; }
for tool in git node npm python3; do command -v "$tool" >/dev/null || { echo "$tool is needed" >&2; exit 1; }; done
mkdir -p "$WORK" "$SLEEVETUG_HOME"
chmod 700 "$SLEEVETUG_HOME"
printf '{ "deck": { "enabled": true } }\n' >"$SLEEVETUG_HOME/settings.json"
started=$(python3 -c 'import time; print(time.time() * 1000)')

commit() { # project, message
  git -C "$WORK/$1" add -A
  git -C "$WORK/$1" -c user.name=Demo -c user.email=demo@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm "$2"
}

for p in atlas-api field-data ledger storefront; do
  (cd "$ROOT/demo/$p" && find . -type f ! -name '._*' ! -name .DS_Store ! -name hourly.csv ! -path '*/node_modules/*' ! -path './dist/*') |
    while read -r f; do mkdir -p "$WORK/$p/$(dirname "$f")"; cp -X "$ROOT/demo/$p/$f" "$WORK/$p/$f"; done
  git -C "$WORK/$p" init -q -b main
done

echo "atlas-api: a test that passed, two commits, then fails"
sed -i '' 's/Math\.floor/Math.round/' "$WORK/atlas-api/src/invoice.js"
commit atlas-api "Invoice totals"
(cd "$WORK/atlas-api" && "$TUG" run --label "unit tests" -- npm test >/dev/null)
printf '\nexport function lineCount(lines) {\n  return lines.length;\n}\n' >>"$WORK/atlas-api/src/invoice.js"
commit atlas-api "Add a line count for the export header"
sed -i '' 's/Math\.round/Math.floor/' "$WORK/atlas-api/src/invoice.js"
commit atlas-api "Round totals down to match the ledger export"
(cd "$WORK/atlas-api" && "$TUG" run --label "unit tests" -- npm test >/dev/null) || true

echo "storefront: a build on the deck, and a flaky check"
printf 'dist/\n.attempts\n' >"$WORK/storefront/.gitignore"
cat >"$WORK/storefront/check.sh" <<'SH'
# Fails every other time, on purpose: this is the demo's flaky command.
n=$(( $(cat .attempts 2>/dev/null || echo 0) + 1 )); echo "$n" > .attempts
STEP_MS=100 npm run build
if [ $((n % 2)) = 0 ]; then echo "error: checkout smoke check timed out after 5000 ms" >&2; exit 1; fi
echo "checkout smoke check passed"
SH
commit storefront "Storefront build and smoke check"
(cd "$WORK/storefront" && for _ in 1 2 3; do "$TUG" run --label "smoke check" -- sh check.sh >/dev/null 2>&1 || true; done)
(cd "$WORK/storefront" && "$TUG" saved add --deck "Build storefront" -- npm run build >/dev/null)
(cd "$WORK/atlas-api" && "$TUG" saved add --deck "Unit tests" -- npm test >/dev/null)
"$TUG" saved run "Build storefront" >/dev/null

typical=${TYPICAL:-45}
batches=$(( (typical * 2 + 2) / 3 ))
echo "field-data: three ingest runs of about ${typical}s, then one that keeps going"
printf 'hourly.csv\n' >"$WORK/field-data/.gitignore"
printf 'python3 ingest.py "${BATCHES:-%s}"\n' "$batches" >"$WORK/field-data/ingest.sh"
commit field-data "Hourly means"
for _ in 1 2 3; do (cd "$WORK/field-data" && BATCHES=$batches "$TUG" run --headless --label ingest -- sh ingest.sh >/dev/null 2>&1) & done
wait
(cd "$WORK/field-data" || exit; BATCHES=600 nohup "$TUG" run --headless --label ingest -- sh ingest.sh >/dev/null 2>&1 &)

echo "ledger: an agent waiting for approval (real hook payloads)"
commit ledger "Totals to November"
cat >"$DEMO/agent.py" <<'PY'
"""Plays an agent's part: sends the hook payloads Claude Code would, then stays alive."""
import json, subprocess, sys, time
tug, project, session, command = sys.argv[1:5]

def send(event, **extra):
    payload = {"session_id": session, "cwd": project, "hook_event_name": event, **extra}
    return subprocess.run([tug, "hook", "claude"], input=json.dumps(payload).encode(), capture_output=True).stdout.decode()

send("SessionStart", source="startup")
send("UserPromptSubmit", prompt="Add the December total to totals.csv")
answer = send("PermissionRequest", tool_name="Bash", tool_input={"command": command})
if answer:
    print("answered:", answer.strip(), flush=True)
    if '"allow"' in answer:
        send("PostToolUse", tool_name="Bash", tool_input={"command": command})
    send("Stop")
time.sleep(4 * 3600)
PY
nohup python3 "$DEMO/agent.py" "$TUG" "$WORK/ledger" demo-ledger "echo '2026-12,503100' >> totals.csv" >"$DEMO/agent.log" 2>&1 &
echo $! >"$DEMO/pids"

echo "another tool: tug signal"
(cd "$WORK/storefront" && "$TUG" signal turn --tool "T3 Code" --session demo-t3 "Checkout refactor is ready for review" >/dev/null)

sleep 2
# A catch-up covering everything above, as if you had been away while it happened.
printf '{"from":%s,"to":%s}\n' "$started" "$(python3 -c 'import time; print(time.time() * 1000)')" >"$SLEEVETUG_HOME/away.json"

failed=$("$TUG" list --all --json | python3 -c 'import json,sys; print(next(r["id"] for r in json.load(sys.stdin) if r["state"] == "failed" and r["projectName"] == "atlas-api"))')
echo
"$TUG" list
run="SLEEVETUG_HOME='$SLEEVETUG_HOME' '$APP/Contents/MacOS/Sleevetug' -ui.welcomed YES"
cat <<EOF

Demo ready in $DEMO
  Command line   export SLEEVETUG_HOME='$SLEEVETUG_HOME'; '$TUG' why $failed; '$TUG' away
  Quit any running Sleevetug first, then one of:
  Panel          $run --show-panel
  Failed run     $run --show-detail $failed
  Catch-up       $run --show-catchup
  Settings       $run --show-settings
  Records        $run --show-records
  Web deck       '$0' deck '$DEMO'        (while the app runs)
  Answerable     '$0' ask '$DEMO'         (while the app runs)
  Clean up       '$0' stop '$DEMO'
EOF
