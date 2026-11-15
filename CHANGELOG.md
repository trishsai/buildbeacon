# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). This project is in alpha, so anything can still change between releases.

## [0.1.0-alpha.1] - 2026-12-25

First usable build, published as the **Alpha 1** release.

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

[0.1.0-alpha.1]: https://github.com/trishsai/buildbeacon/releases/tag/v0.1.0-alpha.1
