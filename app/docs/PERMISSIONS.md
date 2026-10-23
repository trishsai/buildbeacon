# Permissions and privacy

| Permission | When | Status |
|---|---|---|
| Notifications | success, failure, needs you, your turn | implemented; prompt and delivery not verified live |
| Automation (Terminal / iTerm2) | first "Show Terminal Tab" | selecting a Terminal window tested live; the macOS prompt itself was not seen during testing |
| Login item | "Launch at login" (`SMAppService`) | implemented; not verified live, and ad-hoc signing may need approval in Settings |
| Keychain | your AI API key (this device only) | implemented; not verified live |
| Network | only the AI provider, only on click | implemented; no live call |

No Accessibility, Screen Recording or Full Disk Access is requested. Running a command in a protected folder
(Desktop, Documents, removable volumes) from the app may make macOS ask.

## Data on disk

Commands and their output can contain secrets. They stay in the BuildBeacon folder (0700/0600), are bounded by
retention, and are **not** redacted on disk. Redaction is applied before anything is sent to an AI provider and to
agent prompt labels and tool summaries; it is best effort, not a guarantee. Check the preview before sending.

## Files written outside the store

Only on request: `~/.local/bin/beacon` (a link; an existing foreign file is never replaced) and the agent hook
config, with a backup.

## Signing

The app is ad-hoc signed and not notarized. A downloaded copy is blocked by Gatekeeper until allowed in
System Settings → Privacy & Security. Rebuilding changes the signature, so macOS may ask for permissions again.

## Tested

Automated tests cover file modes, log cap, retention, redaction and endpoint rules (http only for localhost).
