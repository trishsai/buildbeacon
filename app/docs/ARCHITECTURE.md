# Architecture

```
terminal ─ beacon run ─ PTY/pipes ─ your command ──┐
Claude Code / Codex ─ hook ─ beacon hook ──────────┼─> store (files) ─ FSEvents ─> menu-bar app
app ─ starts `beacon run --headless` (detached) ───┘
```

There is no daemon and no network service. The CLI records without the app running; the app is a reader
that can also acknowledge, stop and start.

| Part | Where | Role |
|---|---|---|
| `CBeaconPTY` | C | `openpty`/`fork`/`exec`, process table and environment via `sysctl` |
| `BeaconCore` | Swift library | models, store, supervisor, process tree, output analysis, hooks, installer, redaction, AI request |
| `beacon` | CLI | `run list show stop saved hooks hook` |
| `BuildBeacon` | AppKit/SwiftUI, LSUIElement | `Services/` (logic), `UI/` (views only) |

## Store

`~/Library/Application Support/BuildBeacon/` (override with `BUILDBEACON_HOME`):

```
runs/<id>/run.json      current record, replaced atomically (temp + rename)
         events.jsonl   append-only history
         output.log     captured output, capped; the newest part is kept
         stop.json      who asked to stop
settings.json  hooks-seen.json  installs/  bin/beacon
```

Directories are 0700 and files 0600. Every read-modify-write of a record holds a per-run `flock`, so parallel
hook processes, the supervisor and the app don't overwrite each other. Unreadable records are skipped.
Retention (default 14 days, 500 runs, 5 MB per log) never removes active runs.

## States and honesty rules

| State | Set only when |
|---|---|
| running | the process is alive, or a hook said the agent is working |
| needsInput | a documented hook event asked for approval or an answer. Never from silence |
| yourTurn | `Stop`, `idle_prompt` or `Interrupt`. Not a claim of success |
| succeeded / failed | the exit status; or, for agents, `StopFailure` (failed only) |
| cancelled | stopped from BuildBeacon, Ctrl-C, or the terminal closing |
| ended | the agent session ended |
| unknown | the supervisor or agent process is gone and nothing recorded how it finished |

No progress is estimated. "Last event" is a real output line or hook event.

## Supervising

- Terminal attached (stdout is a TTY): the child gets its own PTY, so colour, prompts, resizing and Ctrl-C behave
  as usual. Redirected: pipes, with stdout and stderr kept separate. Off the PTY, stderr is teed through a pipe
  so errors are recorded, which means stderr is not a TTY there.
- Exit status passes through, including death by signal. If recording fails, the command still runs.
- Stop: SIGINT, then SIGTERM, then SIGKILL (3 s apart; `BUILDBEACON_STOP_GRACE`). The tree is followed by parent
  links, session and process group, and the `BEACON_RUN_ID` environment marker. Each signal is sent only if the
  PID still has the recorded kernel start time.
- Only commands BuildBeacon started can be stopped. Agent sessions cannot.

## Known limits

- A daemon that double-forks and detaches within half a second **and** is an Apple system binary can survive Stop:
  macOS hides those processes' environment.
- No "approval granted" hook exists. After you approve, the run shows *Needs you* until the tool finishes.
- Claude Code runs `PostToolUseFailure`, not a distinct event, when an approved tool fails; that also clears the request.
- A Codex turn that dies (seen: not logged in) sends no hook, so the session shows *Running* until it ends.
- Error lines are picked by patterns. Unusual formats may be missed; `output.log` has everything captured.
- Records older builds cannot decode are skipped, not migrated.
- tmux: the app brings the terminal forward but does not select the pane.
