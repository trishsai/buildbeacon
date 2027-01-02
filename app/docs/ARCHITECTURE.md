# Architecture

```
terminal ─ tug <command> ─ PTY/pipes ─ your command ──┐
Claude Code / Codex ─ hook ─ tug hook ────────────────┼─> store (files) ─ FSEvents ─> menu-bar app
any other tool ─ tug signal ──────────────────────────┘                                  │
browser / Stream Deck ─ HTTP + SSE (loopback; LAN only if chosen) ─ DeckServer ──────────┘
```

There is no daemon and no cloud service. The CLI records without the app running. The app reads the store, can
acknowledge, stop and start, and, when switched on, serves the deck.

| Part | Where | Role |
|---|---|---|
| `CTugPTY` | C | `openpty`/`fork`/`exec`, process table and environment via `sysctl` |
| `TugCore` | library | models, store, supervisor, hooks, installer, git capture, history, catch-up, signals, answers, links, return to work, redaction, AI request |
| `TugDeck` | library | HTTP parsing, `DeckServer`, deck state and actions (no UI, so it is testable) |
| `tug` | CLI | `run list show why away next stop saved signal hooks hook` |
| `Sleevetug` | AppKit/SwiftUI, LSUIElement | `Services/` (logic), `UI/` (views only), `Resources/deck` (web page) |
| `integrations/streamdeck` | Node, no packages | Stream Deck plugin, a client of the loopback API |

## Store

`~/Library/Application Support/Sleevetug/` (override with `SLEEVETUG_HOME`):

```
runs/<id>/run.json      current record, replaced atomically
         events.jsonl   append-only history
         output.log     captured output, capped; the newest part is kept
         stop.json      who asked to stop
answers/<id>.request.json, <id>.decision.json     an approval a hook is waiting on
app.json                the running app (so hooks only wait when someone can answer)
deck.json               port and loopback token, while the deck runs
deck-pairing.json       token for paired devices
away.json               the last absence
settings.json  hooks-seen.json  installs/  bin/tug
```

Directories are 0700 and files 0600. Every read-modify-write of a record holds a per-run `flock`. Unreadable
records are skipped. Retention (default 14 days, 500 runs, 5 MB per log) never removes active runs, but it does
limit how far back history and "last passed" can see.

On first use with no `Sleevetug` folder, an existing `BuildBeacon` folder is **copied** (not its `bin/`, temporary
files or dotfiles). The old one is never changed or deleted. The stored AI key is not carried over.

## States and honesty rules

| State | Set only when |
|---|---|
| running | the process is alive, a hook said the agent is working, or a tool signalled `working` |
| needsInput | a hook asked for approval or an answer, or a tool signalled `needs`. Never from silence |
| yourTurn | `Stop`, `idle_prompt`, `Interrupt`, or `turn`. Not a claim of success |
| succeeded / failed | the exit status; `StopFailure` (failed only); or `done` / `fail` from a tool |
| cancelled | stopped from Sleevetug, Ctrl-C, or the terminal closing |
| ended | the agent or tool session ended |
| unknown | the supervisor or agent process is gone, or a tool has been silent for a day |

A record made by `tug signal` carries the tool's name and every description says who reported it.

## Run memory

- **Git context** (head, branch, dirty, changed paths ≤200, a hash of the uncommitted content) is read on a
  background queue after the child has started, with a 3 s limit. It never delays the command; a command shorter
  than the capture waits at most 0.75 s at the end. It runs the real `git` with hooks and fsmonitor off and takes
  no locks. The hash is omitted when it cannot be complete (over 2000 entries or 64 MB, submodules, time out).
- **The same command** means the same directory and command line. Typical time is the median of the last 10
  successes, only with 3 or more. **Flaky** means one code state (same clean commit, or same uncommitted hash)
  has both passed and failed. Ignored files, the environment and the network are not part of that state.
- **Since it last passed** compares the two commits with `git`, lazily and with a time limit, and says why when
  it cannot (not a repository, never passed, commit gone).
- **Away** means the screen is locked, the display or Mac asleep, or no input for N minutes (default 5), read
  from system notifications and the idle timer; no permission is needed. Absences under a minute are ignored.

- **Running it again answers it.** A new run of the same command in the same folder marks the earlier failure as
  seen. Lists show the latest run of each command, and the catch-up folds repeats into how the last one ended.

## In the island and the notch

`ScreenShape` reads the cutout from the display itself: `safeAreaInsets.top` and the two auxiliary areas beside it.
No width is hard-coded. A cutout narrower than two and a half times its height is treated as a Dynamic Island, since
no `NSScreen` property says which of the two it is.

- **Dynamic Island, macOS 27.3 or later.** What is running is an ActivityKit Live Activity, drawn by macOS from the
  `SleevetugLive` widget extension: compact, minimal and expanded views. A click on the compact view expands it, and a
  click on the expanded view opens the run in the app. macOS only starts one while the app has a window on screen. It
  ends when nothing is left to say, old failures leave after ten minutes, and it ends when the app quits. The app draws
  nothing at rest.
- **Asking from the island.** When a run starts waiting, the app updates the activity with an `AlertConfiguration` and
  macOS opens the island by itself, with the request, Deny and Allow once. The request is shown only if all of it fits
  (`IslandText`: three lines of 40 monospaced columns, no invisible or direction-changing characters). Otherwise there
  is Deny and Review, which opens the run in the app. A question Sleevetug can't answer gets Open. The request is part
  of the activity's content, marked privacy-sensitive; the banner form has neither the request nor buttons.
- **Why the buttons are links.** A Live Activity's buttons can run a `LiveActivityIntent`, but macOS did not deliver
  one to this app: its signature is ad hoc, and `linkd` rejects the client for having no team ID. So they are
  WidgetKit `Link`s to `sleevetug://island/<token>/allow` or `deny`. The token is random and new for each request,
  Allow once is not a link for the first second, and an answer is sent only while that request is still the one on
  show and still waiting (`IslandGate`).
- **What the island can't do.** macOS closes the opened island after about three seconds, and there is no API to change
  that. Resting the pointer on it keeps it open; a click on the compact view brings it back. In a full-screen
  app the compact view is hidden along with the menu bar, so once the island closes nothing shows until the pointer is
  at the top of the screen. No card is dropped in that case.
- **Cards and the panel** are the app's own borderless window, one level below the system's island, so the island stays
  on top of it.
- **Without a Live Activity** (turned off, refused, or built with an older SDK) the app shows a small pill either side
  of the island, and a waiting request gets the card.
- **Notch.** The same window over the notch, with a short row under it while something is going.

On a display with neither, it uses the menu bar, or draws a notch if you ask for one in Settings. While it speaks for a
run, no macOS notification is sent for it unless you turn both on.

Only a signed-in copy macOS knows about can start a Live Activity: run from a temporary folder, the request fails with
`unsupportedTarget`. An ad hoc signature is enough; no developer account is needed.

## Supervising

- Terminal attached: the child gets its own PTY, so colour, prompts, resizing and Ctrl-C behave as usual.
  Redirected: pipes, stdout and stderr kept separate. Off the PTY, stderr is teed, so it is not a TTY there.
- Exit status passes through, including death by signal. If recording fails, the command still runs.
- Stop: SIGINT, SIGTERM, SIGKILL, 3 s apart (`SLEEVETUG_STOP_GRACE`), following the process tree. Each signal is
  sent only if the PID still has the recorded start time. Only commands Sleevetug started can be stopped.

## Deck

Off by default. `GET /api/state` returns the state; `GET /api/events` streams it as server-sent events (only on
real changes, plus a heartbeat every 15 s); clients count the seconds themselves.
`POST /api/action` takes `{action, id, confirm}`:

| action | id | does |
|---|---|---|
| `next`, `catchup` | | brings it up on the Mac |
| `open`, `seen` | run | |
| `start` | saved command | only commands marked for the deck |
| `stop` | run | needs `confirm: true` |
| `allow`, `deny` | `answerID` | once, only while the hook waits. The web page and the plugin send it after a 0.7 s hold |

Security is in [PERMISSIONS.md](PERMISSIONS.md).

## Known limits

- A daemon that double-forks and detaches within half a second **and** is an Apple system binary can survive Stop.
- No "approval granted" hook exists. After you approve in the terminal, the run shows *Needs you* (and, with
  answering on, may still offer Allow/Deny) until the tool finishes. A later answer from the app is ignored.
- A Codex turn that dies (seen: not logged in) sends no hook, so the session shows *Running* until it ends.
- Error lines are picked by patterns; `output.log` has everything captured.
- tmux: the app brings the terminal forward but does not select the pane.
