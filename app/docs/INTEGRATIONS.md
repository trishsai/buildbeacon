# Integrations

## Answering approvals from the app or deck

Setting `answerFromApp`, off by default. While it is on and the app is running, the `PermissionRequest` hook waits
for **Allow once** or **Deny** (never "always"), then returns the decision. With no answer it exits with no output
and the agent's own prompt takes over. A request is offered only if the whole command, path or URL can be shown
(500 characters or fewer, nothing redacted); questions and plan approvals are never offered.

**Tested live, 26 Dec 2026**, with the built app, the installed `tug` hooks, **Claude Code 2.1.358** and
**Codex 0.179.0**, in temporary config folders. The model behind each CLI was a local mock that asked to run
`touch approved.txt`; no real model was called.

| Case | Claude Code | Codex |
|---|---|---|
| Terminal prompt while the hook waits | **shown and answerable** | **hidden** ("Running hook") |
| Allow from the deck | command ran | command ran, no prompt |
| Deny from the deck | blocked, reason "Denied from Sleevetug" | blocked, same reason |
| No answer in time | prompt stays; nothing offered any more | prompt appears after the wait (15 s default) |
| Answered in the terminal first | ran at once; the hook kept waiting and a later answer was ignored | not possible while hidden |
| Terminal closed while waiting | request withdrawn, no hook left running | same |

Because Codex hides its prompt, its wait is short (15 s, at most 30). Claude's default is 90 s (at most 120).
Not tried: Claude's "No, and tell Claude what to do differently" menu choice during a wait.
Codex runs used `--dangerously-bypass-hook-trust`.

## Hooks, earlier observations

Seen on 25 Dec 2026 with Claude Code 2.1.346 and Codex 0.179.0, using this app under its earlier name. The event
handling is the same code; these scenarios were **not repeated** after the rename.

| Scenario | Observed |
|---|---|
| `claude -p` | SessionStart, prompt, Stop, SessionEnd recorded |
| Claude approval prompt: Yes / No / Esc | needsInput, cleared by PostToolUse, or "Turn interrupted" |
| Claude `AskUserQuestion` | needsInput with the question, cleared after answering |
| `codex exec` | SessionStart, prompt, Pre/PostToolUse, Stop, SessionEnd |
| `codex app-server` approval, accept and decline | needsInput, then yourTurn |

**Not verified live:** the Codex `/hooks` trust screen; `StopFailure`, `Elicitation`, `PermissionDenied`, idle
notification.

Fixture-tested: every event mapping (`Tests/TugCoreTests/HookTests.swift`), installer merge, idempotence, restore,
replacing the old `beacon hook` entries, and refusing invalid JSON.

## Installer

`tug hooks install claude|codex` (or from the app). Targets `$CLAUDE_CONFIG_DIR|~/.claude/settings.json` and
`$CODEX_HOME|~/.codex/hooks.json`; `--config` overrides. Existing hooks are kept, a backup is written beside the
file, re-running changes nothing, and uninstall removes only Sleevetug's entries. Entries from the earlier name are
replaced. The `PermissionRequest` hook's timeout is 130 s (Claude) or 40 s (Codex) so it can wait.

**Codex needs trust:** hooks are skipped until you run `/hooks` in Codex and trust them.

Only the JSON each hook receives is read. No transcripts, app databases or screen scraping.

## Any tool: `tug signal`

```sh
tug signal working --tool "T3 Code" --session "$ID" "Refactoring checkout"
tug signal needs   --tool "T3 Code" --session "$ID" "Which database?"
tug signal done    --tool "deploy.sh" "Shipped to staging"
```

`working | needs | turn | done | fail | end`. With `--session`, one record per session; without, the open record
for that tool and folder. A tool silent for a day is marked unknown. This is the tool's own claim: Sleevetug cannot
check it. No T3 Code, Grok Build, Muse or Cursor integration was built or tested; they can call this command.

## Deck clients

- **Web page** (`Resources/deck`): checked in headless Chrome at tablet and phone sizes, including Allow reaching
  a waiting hook. Not tried on a real iPad, phone or Steam Deck.
- **Stream Deck plugin** (`integrations/streamdeck`): passes Elgato's validator and is **tested against a simulated
  Stream Deck**, not the Stream Deck app or hardware. Keys are SVG data URIs, which Elgato's
  [keys guide](https://docs.elgato.com/streamdeck/sdk/guides/keys) lists as supported and recommended.

## Hot keys and links

Global shortcuts (Carbon, no permission) for *next*, *panel* and *catch-up*, unset by default; F13–F20 work alone,
so macro pads and control surfaces can send them. Registration is checked; **a key press firing was not verified**
(synthetic events do not reach hot keys).

`sleevetug://next`, `panel`, `catchup`, `run/<id>`: navigation only. The Dynamic Island's buttons use
`sleevetug://island/<token>/allow` and `deny`, which do nothing without the one-time token of the request on show.
No link can start or stop anything.
`panel` was tried live; the others are covered by parser tests.

## Return to work

| Where it ran | Action | Status |
|---|---|---|
| Terminal.app | select the tab by tty (AppleScript) | tested live under the earlier name |
| iTerm2 | select by session id or tty | implemented; not run live |
| VS Code, Cursor, Zed, Xcode, JetBrains, Windsurf | open the project | implemented; not run live |
| Other apps | activate the app | implemented; not run live |
| Started by the app, or tab closed | Terminal in the folder | implemented; not run live |
| Agent session gone | `claude --resume` / `codex resume` | implemented; not run live |

## AI explanation

Anthropic or an OpenAI-compatible endpoint, with your key, only on click. Tested by fixture; **no real provider
was called.**
