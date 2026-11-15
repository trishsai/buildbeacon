<p align="center">
  <img src="docs/screenshots/hero.png" alt="BuildBeacon: know which run needs you. The menu bar panel listing four runs, and the record of a failed test." width="100%">
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-1F6DEB" alt="MIT License"></a>
  <a href="https://github.com/trishsai/buildbeacon/actions/workflows/checks.yml"><img src="https://github.com/trishsai/buildbeacon/actions/workflows/checks.yml/badge.svg" alt="Checks"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-171C21" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Status-Alpha%201-8F5B00" alt="Alpha 1">
</p>

<p align="center">
  <a href="https://buildbeacon-app.vercel.app">Website</a> ·
  <a href="https://github.com/trishsai/buildbeacon/releases/tag/v0.1.0-alpha.1">Download</a> ·
  <a href="#install">Install</a> ·
  <a href="#use">Use</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#status">Status</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

## What is BuildBeacon?

When you have a build, a test run, a script and a coding agent going at once, the useful question is not "did something finish?" but **"which one needs me, and what happened while I was away?"**

BuildBeacon is a small macOS menu bar app that keeps a **run record** for each one. A record holds the project and folder, the exact command or session, when it started and how long it ran, the last real event, how it ended, the lines it printed when it broke, its searchable log, and a button that takes you back to where it is running.

It is deliberately not a progress bar and not a guess:

- A process that goes quiet is still **running**. "Needs you" appears only when Claude Code or Codex sends the documented event that asks for approval or an answer.
- There are no percentages unless a command reports one.
- A finished agent turn is **your turn**, never "succeeded".

No account, no server, no analytics. Everything is plain files on your Mac.

## Features

- **Menu bar first.** One fact at a glance: all quiet, running, or the name of the project that needs you. An optional indicator sits beside the notch and is used automatically when the notch hides the menu bar icon.
- **Panel grouped by project, attention first.** Every run draws a thin trace on one shared clock that ends at *now*. Amber hatching is time spent waiting for you.
- **A real record.** Exit status, the lines that matter with their line numbers, the files they mention, a timeline, and a log you can search.
- **Back to the work.** Select the exact Terminal or iTerm2 tab, open the file at the line, open the folder, or get the command that resumes an agent session.
- **Stop it properly.** After confirmation it interrupts the command and everything it started, then escalates, and the record says who cancelled it.
- **`beacon` command.** `beacon run -- npm test` keeps the command's colours, prompts, Ctrl-C and exit code, and records whether or not the app is open.
- **Claude Code and Codex** through each tool's own hooks, with a backup and a one-step undo.
- **Quiet by choice.** Notifications with quiet hours and per-project mutes, saved commands, project labels, and history with retention you set.
- **Optional AI explanation.** Bring your own provider key. You read the exact text before it is sent, secrets are redacted on a best-effort basis, and the answer is labelled as an interpretation beside the original error.
- Native AppKit and SwiftUI with no third-party packages, and a panel you can drive from the keyboard. Reduce Motion is handled in the code but has not yet been checked in the running app.

## Screenshots

These are captures of the running app, not mockups. The demo projects behind them are in [`demo/`](demo).

<table>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshots/panel-list.png" alt="The panel: ledger needs you, atlas-api failed, field-data running, storefront succeeded"><br><sub><b>Everything at once.</b> What needs you comes first.</sub></td>
    <td align="center" width="25%"><img src="docs/screenshots/panel-failed.png" alt="The record of a failed npm test with the printed assertion error, the files it mentioned and a timeline"><br><sub><b>A failed test,</b> with the lines that matter.</sub></td>
    <td align="center" width="25%"><img src="docs/screenshots/panel-log.png" alt="The log of the failed run with a search for 2163 highlighted, match 1 of 2"><br><sub><b>Its log, searched.</b></sub></td>
    <td align="center" width="25%"><img src="docs/screenshots/panel-input.png" alt="A Claude Code session asking for approval to edit totals.csv, with an amber hatched timeline"><br><sub><b>An agent asking.</b> Only because its hook said so.</sub></td>
  </tr>
</table>

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/records-window.png" alt="The Run records window: a sidebar of runs grouped by project beside one run's record"><br><sub>The Run records window.</sub></td>
    <td width="50%"><img src="docs/screenshots/panel-list-light.png" alt="The panel in the light appearance" width="260"><br><sub>Light appearance. The state shapes carry meaning as well as colour.</sub></td>
  </tr>
</table>

A 22-second recording of the real app (open a failed test, find the wrong number in its log, stop a running script) is on the [website](https://buildbeacon-app.vercel.app/#film), and the file is [`site/img/demo.mp4`](site/img/demo.mp4).

## Install

**Needs macOS 14 or later.** The build contains Apple silicon and Intel code. It has so far been tried on one Apple silicon Mac running macOS 15.

1. Download **BuildBeacon.zip** from the [Alpha 1 release](https://github.com/trishsai/buildbeacon/releases/tag/v0.1.0-alpha.1) and check it against the SHA-256 listed there:

   ```sh
   shasum -a 256 -c BuildBeacon.zip.sha256
   ```

2. Unzip it and move **BuildBeacon** to Applications.
3. Open it. This build is ad-hoc signed and **not notarised**, so macOS blocks the first launch. Go to **System Settings, Privacy & Security** and choose **Open Anyway**. If you would rather not, [build it yourself](#build-from-source).
4. The welcome window explains the permissions and lets you run one real command straight away.
5. To record from your own terminal, press **Install beacon command** there or in Settings, General. It links `~/.local/bin/beacon`; make sure that folder is on your `PATH`.

## Use

```sh
beacon run -- npm test                                   # record one command
beacon run --label "API tests" --project atlas -- npm test
beacon list                                              # recent runs (--all, --json)
beacon show <id> --log                                   # one record and its output
beacon stop <id>                                         # stop a command BuildBeacon started
beacon saved add tests -- npm test                       # save one to run from the app
beacon hooks install claude                              # or: codex
```

You can also start a command from the app with **Run a command**.

| Key | In the panel |
|---|---|
| Up, Down, Return | Choose and open a run |
| Command-Return | Go back to its terminal |
| Command-F | Search its log |
| Command-. | Stop it (asks first) |
| Escape | Step back, then close |

### Claude Code and Codex

`beacon hooks install claude` (or `codex`, or use Settings, Agents) adds entries to that tool's own documented hooks. Your other settings are kept, a backup is written beside the file, and `beacon hooks uninstall claude` (or `codex`) removes exactly those entries. Codex also asks you to trust new hooks: open it, type `/hooks` and approve them. Until the first event arrives, BuildBeacon says "no event received yet" rather than assuming it works.

Only the JSON each hook receives is read. BuildBeacon does not read transcripts or app databases, and does not scrape any interface.

## How it works

<p align="center">
  <img src="docs/architecture.svg" alt="Commands started with beacon run, and Claude Code or Codex hooks, write run records to local files. The menu bar app watches those files and shows them, and can stop a run or take you back to it." width="100%">
</p>

There is no daemon and no network service. `beacon` records on its own; the app is a reader that can also stop, rerun and start. Each run is a folder of `run.json`, `events.jsonl` and `output.log`, written atomically under a per-run lock so parallel hooks and the supervisor never overwrite each other.

| State | Set only when |
|---|---|
| Running | the process is alive, or a hook said the agent is working |
| Needs you | a documented hook event asked for approval or an answer |
| Your turn | the agent finished its turn. Not a claim of success |
| Succeeded, Failed | the exit status, or an agent's `StopFailure` |
| Cancelled | stopped from BuildBeacon, by Ctrl-C, or by closing the terminal |
| Session ended | the agent session closed |
| Outcome unknown | the supervisor or agent is gone and nothing recorded how it ended |

Read more: [architecture](app/docs/ARCHITECTURE.md), [integrations](app/docs/INTEGRATIONS.md), [permissions](app/docs/PERMISSIONS.md), [competitor research](docs/COMPETITORS.md).

## Permissions and privacy

| Permission | When you are asked | Without it |
|---|---|---|
| Notifications | When you turn them on | The menu bar still shows everything |
| Automation (Terminal, iTerm2) | First time you choose Show Terminal Tab | You find the tab yourself |
| Login item | If you turn on Open at login | Open it yourself |
| Keychain | If you save an AI provider key | No AI explanation |

BuildBeacon never asks for Screen Recording, Accessibility or Full Disk Access. The network is used only for the optional AI explanation, after you approve the exact text.

> **Logs hold whatever your commands print, secrets included.** They are stored unredacted in `~/Library/Application Support/BuildBeacon`, readable only by your account, and removed by the retention you choose (14 days, 500 runs and 5 MB per log by default). Redaction applies only to what is sent to an AI provider.

## Status

Alpha 1. Checked on one MacBook Air with macOS 15.6 on 25 December 2026.

| | What |
|---|---|
| **Used for real** | Recording several commands at once, with success, failure and cancellation. Stopping a running script from the app, with its confirmation, and confirming its process tree was gone. Error lines, files mentioned, timeline and log search. Show Terminal Tab raising the right window for three different runs. The menu bar and notch indicator naming the project that needs you |
| **Used for real, with agents** | Claude Code 2.1.346: approval requests answered yes, no and Escape, and a direct question. Codex 0.179.0: sessions, turns, and approvals accepted and declined through its app server (hook trust was bypassed for these runs) |
| **Automated tests only** | 35 tests. Hook event mapping including failures, elicitation, compaction and dead sessions. Installing and removing hooks. Notification rules. Redaction and AI request and response handling. No real AI provider was called |
| **Built, not yet tried** | Notification banners, launch at login, the Keychain entry, returning to iTerm2 or an editor, Codex's `/hooks` trust screen, Intel Macs, macOS 14 |
| **Future** | Picking the right tmux pane, Developer ID signing and notarisation, automatic updates, more agents that publish documented hooks |

### Known limits

- **Needs you** stays on until the approved tool finishes, because neither agent reports the moment you approve.
- A Codex turn that dies without sending a hook shows *Running* until the session ends.
- An Apple system binary that detaches itself within half a second can survive Stop. macOS hides what is needed to trace it.
- Error lines are chosen by pattern. The full log always has everything that was captured.
- Agent sessions cannot be stopped from BuildBeacon, because it did not start them.
- With tmux it brings the terminal forward but does not select the pane.
- Not notarised, so rebuilding changes the signature and macOS may ask for permissions again.

## Configuration

Settings live in the app (Settings, or `~/Library/Application Support/BuildBeacon/settings.json`). BuildBeacon reads no `.env` file, so the repository has no `.env.example`. These environment variables exist for development and testing:

| Variable | Effect |
|---|---|
| `BUILDBEACON_HOME` | Use this folder instead of `~/Library/Application Support/BuildBeacon`. Handy for a scratch store |
| `BUILDBEACON_STOP_GRACE` | Seconds between the stop signals (default 3) |
| `BUILDBEACON_BUILD_DIR` | Where `build-app.sh` assembles the app (default `~/Library/Caches/BuildBeaconBuild`) |

## Build from source

You need macOS 14 or later and Xcode (or its command line tools) with Swift 6. There are no dependencies to install.

```sh
git clone https://github.com/trishsai/buildbeacon.git
cd buildbeacon

swift test --package-path app          # 35 tests
app/scripts/build-app.sh               # universal, ad-hoc signed: dist/BuildBeacon.zip
app/scripts/demo-runs.sh               # three real runs: one passes, one fails, one keeps going
node scripts/check-site.mjs            # local links and images on the website
python3 -m http.server -d site 4173    # the website, at http://localhost:4173
```

The build output goes to `~/Library/Caches/BuildBeaconBuild`, so it also works from an external drive.

### Repository layout

| Path | What it is |
|---|---|
| `app/Sources/BeaconCore` | The engine: records, supervisor, process tree, hooks, installer, redaction, AI request |
| `app/Sources/beacon` | The command line tool |
| `app/Sources/BuildBeacon` | The app: `Services/` for logic, `UI/` for views |
| `app/Sources/CBeaconPTY` | A small C target for the pseudo-terminal and process table |
| `app/Tests` | The test suite |
| `site/` | The website: static HTML, CSS and JavaScript, no build step |
| `demo/` | Small projects that really pass, fail and keep running ([notes](demo/README.md)) |
| `brand/` | Logo, app icon and the script that renders it |
| `docs/` | Competitor research, diagram, screenshots |
| `scripts/` | Release and site checks |

## Contributing

Issues and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first, especially the honesty rules about states and progress. Security problems: see [SECURITY.md](SECURITY.md).

## Credits and licence

[MIT](LICENSE). The website's typefaces, B612 and B612 Mono, are under the [SIL Open Font License](site/fonts/OFL.txt). BuildBeacon is independent and is not affiliated with Anthropic, OpenAI or Apple.
