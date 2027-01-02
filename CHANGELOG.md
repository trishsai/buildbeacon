# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). This project is in alpha, so anything can still change between releases.

## [Unreleased]

## [0.2.0-alpha.3] - 2027-01-02

### Added

- Dynamic Island support: on macOS 27.3 or later, what is running shows as a system Live Activity.

### Changed

- The card, the panel and the compact view are redrawn with one main action each; the rest is behind “…”. Allow once is disabled for a moment after a request appears.
- The compact view under a notch shows one sign and a few words.
- Buttons that take you back to a run are written like the rest: “Show Terminal tab”, “Open folder in Terminal”, “Resume session”.

### Fixed

- On a Mac with a Dynamic Island, the app no longer draws a black tab over the island.
- The build and demo scripts are executable, so the commands in the README run as written.
- A “…” menu no longer repeats the button beside it.
- `demo-runs.sh` no longer waits for its background job when its output is piped.
- The download no longer carries file paths from the machine that built it.

### Known limits

- Not notarised, so macOS blocks the first launch.
- In a full-screen app, macOS hides the Dynamic Island’s Live Activity along with the menu bar. Cards still open.
- When something else also has a place in the island, macOS shows only Sleevetug’s sign there, without the words or the clock.
- The new layout has not been tried on a notched Mac or on macOS older than 27.3.

## [0.2.0-alpha.2] - 2026-12-26

BuildBeacon is now **Sleevetug**, and `beacon` is now `tug`. Another free Mac app was already called BuildBeacon. Your records and settings are copied over on first launch; the AI key isn’t, so enter it again.

### Added

- The app lives inside the notch: a thread at rest, a card when a run needs you, a glance under the pointer and the full panel on a click. Displays without a notch use the menu bar.
- `tug <command>` works without `run` and `--`.
- What changed: a failed run lists the commits and files since the same command last passed. `tug why` prints the same.
- Flaky verdicts when the same code has both passed and failed, and how long a run usually takes.
- A catch-up card after you’ve been away, and `tug away`.
- Allow once and Deny from the notch, the panel and decks. Off by default.
- The deck: a page for phones, tablets and handhelds, a Stream Deck plugin, and global shortcuts for macro pads. Answers from a deck need a hold.
- `tug signal`, so any script or tool can report in.
- `tug next`, and `sleevetug://` links.

### Changed

- New name, icon, colours, type and website.
- Running a command again answers its earlier failure, and lists show the latest run of each command first.
- macOS notifications stay quiet when the notch has already said it. You can turn both on.

### Known limits

- Not notarised, so macOS blocks the first launch.
- The Stream Deck plugin has only been tested against a simulated Stream Deck.

## [0.1.0-alpha.1] - 2026-12-25

First usable build, published as the **Alpha 1** release, under the name BuildBeacon.

### Added

- Menu bar app with a panel that groups runs by project and puts what needs you first, plus an optional indicator beside the notch (used automatically when the notch hides the menu bar icon).
- The `beacon` command: `run`, `list`, `show`, `stop`, `saved`, `hooks` and `hook`. It keeps the command's colours, prompts, Ctrl-C and exit code, and records whether or not the app is open.
- Run records with the exact command, folder, start time and elapsed time, last event, result, printed error lines with file references, a timeline drawn on one shared clock, and a searchable log.
- Stop with confirmation that interrupts the command and every process it started, then escalates, and records who cancelled it.
- Claude Code and Codex integration through each tool's own documented hooks. "Needs you" appears only when the agent sends the event; silence never counts.
- Return to work: select the Terminal or iTerm2 tab, open the file and line, open the folder, or offer the resume command.
- Notifications with quiet hours and per-project mutes, saved commands, project labels, history with retention, and launch at login.
- Optional AI explanation using your own provider key (kept in Keychain). The exact text is shown before it is sent, secrets are redacted on a best-effort basis, and the answer is labelled as an interpretation beside the original error.
- Website, documentation and the demo projects in `demo/`.

### Known limits

- Not signed with a Developer ID or notarised. macOS blocks the first launch.
- Tested on one Apple silicon Mac running macOS 15. Intel and macOS 14 are built for but untried.
- Not yet tried: notification banners, launch at login, the Keychain entry, returning to iTerm2 or editors, and Codex's hook trust screen.

[0.2.0-alpha.3]: https://github.com/trishsai/sleevetug/releases/tag/v0.2.0-alpha.3
[0.2.0-alpha.2]: https://github.com/trishsai/sleevetug/releases/tag/v0.2.0-alpha.2
[0.1.0-alpha.1]: https://github.com/trishsai/sleevetug/releases/tag/v0.1.0-alpha.1
