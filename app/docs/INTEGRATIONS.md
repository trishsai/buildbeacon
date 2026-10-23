# Integrations

## Implemented and tested live (25 Dec 2026, this Mac)

**Claude Code 2.1.346**, real binary, temporary project, hooks passed with `--settings <temp file>`:

| Scenario | Observed |
|---|---|
| `claude -p` | SessionStart, prompt, Stop, SessionEnd recorded |
| Interactive approval prompt, Yes | needsInput "Bash: touch …", held while the prompt waited, cleared by PostToolUse, then yourTurn, ended |
| Interactive approval prompt, No | needsInput, then "Turn interrupted" |
| Interactive approval prompt, Esc | same as No |
| `AskUserQuestion` | needsInput with the question text, cleared after answering |

**Codex 0.179.0**, real binary and existing ChatGPT login:

| Scenario | Observed |
|---|---|
| `codex exec`, hooks passed as `-c` overrides | SessionStart, prompt, Pre/PostToolUse, Stop, SessionEnd |
| `codex app-server` approval request, accept | needsInput, cleared by PostToolUse, then yourTurn |
| `codex app-server` approval request, decline | needsInput, then yourTurn at Stop |
| `hooks.json` written by our installer (temporary `CODEX_HOME`, logged out) | SessionStart, prompt, SessionEnd fired |

All live Codex runs used `--dangerously-bypass-hook-trust` (app-server: `bypass_hook_trust`).

**Not verified live:** the Codex `/hooks` trust screen; an approval prompt inside the interactive Codex TUI;
`StopFailure`, `Elicitation`, `PermissionDenied`, idle notification.

## Tested by fixture only

Every event mapping including failure, elicitation, interrupt, compaction, background tasks and dead agents
(`Tests/BeaconCoreTests/HookTests.swift`); installer merge, idempotence, byte-for-byte restore, refusal of invalid JSON.

## Installer behaviour

`beacon hooks install claude|codex` (or from the app). Targets `$CLAUDE_CONFIG_DIR|~/.claude/settings.json` and
`$CODEX_HOME|~/.codex/hooks.json`; `--config` overrides. Existing hooks and settings are kept, a backup is written
beside the file, and re-running changes nothing. Uninstall restores the original bytes if nothing else changed the
file; otherwise it removes only BuildBeacon's entries. JSON key order is normalised on write.

The hook command is silent, always exits 0, and does nothing if `beacon` has been deleted. It took about 21 ms here.

**Codex needs trust:** hooks are skipped until you run `/hooks` in Codex and trust them. BuildBeacon reports
"no event received yet" until one actually arrives; it does not read Codex's trust database.

## What is read

Only the JSON each hook receives. No transcripts, app databases or screen scraping. The first line of a prompt
(redacted, 80 characters) labels the session.

## Return to work

| Where it ran | Action | Status |
|---|---|---|
| Terminal.app | select the tab by tty (AppleScript) | tested live: raised the right window for three different runs |
| iTerm2 | select by session id or tty | implemented; script compiles; not run live |
| VS Code, Cursor, Zed, Xcode, JetBrains, Windsurf | open the project in that app | implemented; not run live |
| Other apps | activate the app | implemented; not run live |
| Started by the app, or tab closed | Terminal window in the folder | implemented; not run live |
| Agent session gone | `claude --resume` / `codex resume` in Terminal | implemented; not run live |

## AI explanation

Anthropic Messages API or an OpenAI-compatible `/chat/completions`, with your key, only on click.
Request building, redaction and response parsing are tested by fixture. **No real provider was called.**

## Future

tmux pane selection, more editors, managed/plugin hook packaging.
