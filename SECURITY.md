# Security

## Reporting a vulnerability

Please report it privately through [GitHub's private vulnerability reporting](https://github.com/trishsai/sleevetug/security/advisories/new) instead of opening a public issue. Include the version, what you did, and what you expected. You will get a reply in a few days. This is a small alpha project, so there is no bounty.

## Supported versions

Only the latest release is supported.

## What Sleevetug touches, so you can judge the risk

- **Run records are not redacted on disk.** Commands and their output can contain secrets. The files are readable only by your user account (folders 0700, files 0600), live in `~/Library/Application Support/Sleevetug`, and are deleted by the retention setting (14 days, 500 runs and 5 MB per log by default).
- **Redaction is best effort.** It is applied to anything sent to an AI provider and to agent prompt labels. Always read the preview before sending.
- **Network:** none, unless you add an AI provider and ask for an explanation. Only the text you approved is sent. Plain `http` is accepted only for localhost.
- **The deck** is off until you switch it on, and then listens on this Mac only. Letting phones and tablets in is a separate choice, uses plain HTTP with a private code, and should be kept to networks you trust. See [permissions](app/docs/PERMISSIONS.md).
- **Answering agents** from the app is off until you switch it on. An answer belongs to one request and works once. The Dynamic Island’s buttons are `sleevetug://` links with a random one-time token for the request on show; a link without it does nothing.
- **Your key** is stored in the macOS Keychain on this device.
- **Agent configuration:** installing hooks edits Claude Code's or Codex's own settings file, writes a backup beside it, and can be undone. Nothing is changed until you ask.
- **Permissions:** notifications, Automation for Terminal and iTerm2 (only to select a tab), login item. Never Screen Recording, Accessibility or Full Disk Access.
- **Not notarised in this release.** Verify the SHA-256 shown on the release page before opening it.

Reports about the deck’s access checks, a hook receiving untrusted JSON, process-tree handling that could signal the wrong process, or the store's file permissions are especially welcome.
