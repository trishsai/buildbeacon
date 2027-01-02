# Competitors

> Written before the first release, when Sleevetug was called BuildBeacon. The name was dropped because [another free Mac app](https://github.com/LeiZiKang/BuildBeacon) already used it.

Checked: **2026-12-25** (applies to every entry). Sources are vendor sites, READMEs, store pages and docs, read through a page-fetch tool that summarises long pages. Nothing was installed or tested. Re-open the source before quoting any entry publicly. "Not verified" means the pages read did not establish it; it does not mean the feature is absent.

## Read this first

- **Hook-based "needs input" is not unique.** Several agent monitors use hooks, and so do iTerm2's Claude Code status and others.
- **Exit status for ordinary commands is not unique.** iTerm2 shell integration shows it, and ntfy tools can report it.
- **Jump-back is common.** Do not market it as a differentiator on its own.
- **BuildBeacon's plausible distinction is the combination**: ordinary commands and Claude Code / Codex sessions in one record with exit status, log, timeline and error lines. No product read here documents that whole combination. That is not proof that none exists.
- BuildBeacon statements below were written from the product brief before the build was finished. For what the shipped version does, use the README's status table.

## "Agent Monitor" (several unrelated products)

No single canonical product was identified.

| Product | Tracks | Output / exit / history | Needs input | Jump-back | Price / licence | macOS | Source |
|---|---|---|---|---|---|---|---|
| MrsP-W/agent-monitor | Codex, Claude Code, Antigravity | Last 30 min of session talk; 14 days of project records. Output and exit status not verified | Reads session logs | Terminal tab; other apps brought forward only | Price not verified / MIT | 13+, Apple silicon | https://github.com/MrsP-W/agent-monitor |
| molodykhvitaliy/agent-monitor (AgentBar) | Claude Code, Codex | Last 100 hook deliveries. Output and exit status not verified | Documented hooks | Not verified | Price not verified / Apache-2.0 | 26+ | https://github.com/molodykhvitaliy/agent-monitor |
| Handsomemikezzz/agent-monitor | Claude Code, Codex, Antigravity, T3 Code, Orca | Session state files. Output and exit status not verified | Hooks, session files, transcript polling | App or terminal the session runs in | Price and licence not verified | 13+ | https://github.com/Handsomemikezzz/agent-monitor |
| forloops/agent-monitor | Claude Code, Codex CLI | One JSON record per session. Output not verified | Hooks | Panes/tabs in iTerm2, Terminal, kitty, WezTerm, tmux | Price not verified / MIT | Minimum not verified | https://github.com/forloops/agent-monitor |
| centell/agent-monitor | Claude Code, Codex; shows when a session is running a shell command | Counts and durations, 30 days. Output and exit status not verified | No hooks: Claude's session file; Codex estimated from transcript | Terminal, iTerm2, tmux pane | Price not verified / MIT | Built on macOS 13 SDK, run only on 26 | https://github.com/centell/agent-monitor |
| Asimatasert/agent-monitor (archived; menu app "Agent Bar") | Hermes, Claude Code, Copilot CLI | Sessions, cost, quota history. Exit status not verified | Method not verified | Not verified | Price not verified / MIT | 14+, Apple silicon | https://github.com/Asimatasert/agent-monitor |
| Perch ("Coding Agent Monitor for Mac"; iPhone listing "Perch – Agent Monitor") | 9 agents incl. Claude Code, Codex | Task progress, stats, usage. Output and exit status not verified | Method not verified | "Exact pane" in Warp, iTerm2, Ghostty and more | $29 one-time Mac; iPhone Pro $4.99/mo or $29/yr / commercial | 13+ | https://perch.run/ |
| Vibe Island (App Store name per README: "Vibe Island: AI Agent Monitor") | 25 or 31 agents (sources conflict); background commands an agent started | Usage limits; output and exit status not verified | Method not verified | Exact tab/pane in many terminals | One-time, amount not verified / licence not verified | 14+ | https://github.com/vibeislandapp/vibe-island |

The Perch and Vibe Island App Store pages returned HTTP 429 and were not read.

## NotchNook Pro (agent features)

- **Tracks:** Claude Code, Codex; the changelog adds Cursor, Copilot CLI, Antigravity, Grok in "Advanced mode". Has an in-notch terminal. Recording of ordinary commands: not verified.
- **Output / exit / history:** finished sessions stay under "Completed" until archived; shows the full command when asking approval. Command output, exit status, log search: not verified.
- **Needs input:** agent hooks, plus reading session files. Approve and answer from the notch.
- **Jump-back:** replies go to the session's Terminal or iTerm tab; editor sessions open the project window. Other terminals: not verified.
- **Price / licence:** commercial. Pro lifetime shown as $19 and, on another page, $15 (seasonal offer); about $3/month. Classic $10 lifetime; agent approvals are Pro only.
- **macOS:** 14.6+, Apple silicon (Pro).
- **Sources:** https://lo.cafe/notchnook/pro/ , https://lo.cafe/notchnook/ , https://lo.cafe/changelog/

## Open Island (Octane0411/open-vibe-island)

- **Tracks:** 16 agents incl. Claude Code, Codex, Cursor, Gemini CLI. Ordinary commands: not verified.
- **Output / exit / history:** discovers sessions from local transcripts and persists them across launches. Output and exit status: not verified.
- **Needs input:** mainly hooks (and an OpenCode plugin).
- **Jump-back:** strong. Terminal, iTerm2, Ghostty, WezTerm, Warp, tmux, Zellij and more; workspace-level for editors.
- **Price / licence:** free, GPL-3.0. **macOS:** 14+.
- **Source:** https://github.com/Octane0411/open-vibe-island

## AgentNotch (several products share the name)

| Product | Tracks / keeps | Needs input | Jump-back | Price / licence | macOS | Source |
|---|---|---|---|---|---|---|
| agentnotch.app | 9 agents; token history, plan limits | Approvals shown in notch; method not verified | Terminal tab (Ghostty, iTerm2, Warp, VS Code, Conductor) | Free plan; Pro $4.99 once / licence not verified | Not verified | https://www.agentnotch.app/ |
| AppGram/agentnotch | Claude Code, Codex; tool-call history, cost. Output/exit not verified | Not verified; reads OTLP telemetry | Not verified | Price not verified / MIT | 14+ | https://github.com/appgram/agentnotch |
| Forichok/Agent-Notch | Claude Code, Codex, GLM; session search; daily history held in memory | Hooks and logs; approve from notch | To chat or folder | Free / MIT | 14+, Apple silicon | https://github.com/Forichok/Agent-Notch |
| mattBonfanti/AgentNotch | Claude Code, Codex, OpenCode | Inferred from logs (README calls part of it an inference) | Brings app forward | Price not verified / MIT | Not verified | https://github.com/mattBonfanti/AgentNotch |
| tosaka07/agent-notch | Claude Code, Codex and more | Hooks; approve from notch | cmux pane named | Free / MIT | 26+ | https://github.com/tosaka07/agent-notch |

## AgentPeek

- **Tracks:** 26 or 27 agents (its pages differ). Not a monitor of commands typed in your terminal, but its "Fast Actions" run saved shell commands with live status.
- **Output / exit / history:** session conversation, commands and tool calls; copy session as Markdown; ended sessions drop off the list. Exit status, raw output, search: not verified.
- **Needs input:** installed hooks or plugins plus local process and session data; some agents observe-only.
- **Jump-back:** exact in Warp, WezTerm, Kitty, tmux, Zellij, cmux and editor terminals; app plus optional window in Terminal, iTerm, Ghostty.
- **Price / licence:** $14.99 (1 Mac), $24.99 (2), $34.99 (3), 3-day trial / commercial per-seat.
- **macOS:** 14+, Apple silicon.
- **Sources:** https://agentpeek.app/ , https://agentpeek.app/docs/licensing/ , https://agentpeek.app/docs/host-matrix/

## NotchPal (HEXHAD)

Unrelated projects share the name (a widget notch app, a desktop pet). This entry is the Claude Code companion.

- **Tracks:** Claude Code only. History and output: not verified.
- **Needs input:** hooks posting to localhost; scripts can set state over local HTTP.
- **Jump-back:** Terminal, iTerm, VS Code, Cursor, Claude app.
- **Price / licence:** Android companion free; Mac price and licence not verified.
- **macOS:** 13+. Not notarised.
- **Source:** https://notch-pal-nine.vercel.app/ (the Google Play page was not readable)

## Trgr

- **Tracks:** whatever scripts or agents send it (local REST API, MCP server). It does not watch commands by itself.
- **Output / exit / history:** keeps notification history on disk. Exit status and output only if the sender includes them.
- **Needs input:** no detection documented; the sender decides.
- **Jump-back:** not verified (clicking can open a URL).
- **Price / licence:** $2.99 (store) / $3 once (site); licence not verified. **macOS:** 15.0+ per App Store.
- **Sources:** https://www.fractals.sg/trgr/ , https://apps.apple.com/app/trgr/id6759818499

## Shell notifiers

| Tool | What it does | Exit status / output / history | Needs input | Jump-back | Price / licence, macOS | Source |
|---|---|---|---|---|---|---|
| terminal-notifier | Sends a macOS notification you script | Only what you pass in; lists delivered notifications | Can show buttons or a reply field; no detection | Click can activate an app or run a command | MIT; 10.14+ | https://github.com/julienXX/terminal-notifier |
| noti | Notifies when a wrapped command or watched process finishes | Exit status and output handling not verified | Not verified | Not verified | Price not verified; per-file MPL-2.0 / AGPL mentions, overall licence not verified; macOS supported | https://codeberg.org/roble/noti (GitHub repo archived) |
| ntfy (ntfy.sh) | Push to phone or desktop; `--wait-cmd` wraps a command | Reports success/failure and duration; documented shell function includes exit code. Server message history not verified | Not verified | Not verified | Price/licence/macOS minimum not verified | https://docs.ntfy.sh/subscribe/cli/ , https://docs.ntfy.sh/examples/ |
| dschep/ntfy (separate project) | **Automatic** shell integration for long commands | Passes return code; output not verified | Not verified | Focus check for Terminal/iTerm2; click-back not verified | GPL-3.0; minimum not verified | https://github.com/dschep/ntfy |

## iTerm2

- **Tracks:** ordinary commands (with shell integration); Claude Code status via its hooks integration; Codex if you add hooks yourself; other programs via escape codes.
- **Output / exit / history:** return code, directory and running time for past commands; command history (up to 200 per user/host when saved); select last command's output. Remembers which agent conversation ran in a session.
- **Needs input:** hook-reported "waiting" state; a password-manager trigger for password prompts.
- **Alerts / jump-back:** "Alert on next mark", triggers, Notification Center; clicking a session notification reveals that session.
- **Price / licence:** free, GPL v2. **macOS:** current 3.7.10 needs 13+ (home page still says 10.14+).
- **Sources:** https://iterm2.com/documentation-shell-integration.html , https://iterm2.com/claude-code-integration.html , https://iterm2.com/documentation-session-status.html , https://iterm2.com/downloads.html

## Warp

- **Tracks:** long-running commands and password prompts; agent notifications for Warp Agent, Claude Code (plugin), Codex (config), OpenCode.
- **Output / exit / history:** not verified from the pages read.
- **Needs input:** password prompt for commands (mechanism not verified); "Request" notifications for agents.
- **Jump-back:** in-app toast or mailbox opens the agent's tab; desktop-notification click not verified. Only for sessions inside Warp.
- **Price / licence:** free tier, paid plans from $20/month (an $18 figure also appears); AGPL-3.0 with MIT UI crates. **macOS:** 10.14+.
- **Sources:** https://docs.warp.dev/terminal/more-features/notifications/ , https://docs.warp.dev/agents/capabilities/agent-notifications/ , https://www.warp.dev/pricing , https://github.com/warpdotdev/warp

## Claude Code built-in

- **Tracks:** its own sessions. `claude agents` (research preview) lists background sessions with Needs input, Working, Completed, Failed, Stopped.
- **Output / exit / history:** local transcripts and resume. A per-command exit-status record: not verified.
- **Needs input:** native; `Notification` and `PermissionRequest` hooks.
- **Alerts / jump-back:** desktop notification by default in Ghostty, Kitty, iTerm2 (iTerm2 needs a setting); bell or nothing elsewhere. Click-to-return: not verified.
- **Price / licence:** needs a paid plan or Console account; proprietary. **macOS:** 13+.
- **Sources:** https://code.claude.com/docs/en/terminal-config , https://code.claude.com/docs/en/agent-view , https://code.claude.com/docs/en/hooks-guide , https://code.claude.com/docs/en/setup

## Codex built-in

- **Tracks:** its own sessions.
- **Output / exit / history:** transcripts stored under `CODEX_HOME`. A per-command exit-status record: not verified.
- **Needs input:** `tui.notifications` covers `approval-requested` and turn complete; `PermissionRequest` hook. The external `notify` program lists only turn complete.
- **Alerts / jump-back:** OSC 9 or bell. Click-to-return: not verified.
- **Price / licence:** ChatGPT plan or API key; CLI is Apache-2.0. **macOS:** minimum not verified.
- **Sources:** https://learn.chatgpt.com/docs/config-file/config-advanced , https://learn.chatgpt.com/docs/hooks , https://github.com/openai/codex

## Publishable comparison, by category

Publish only once the BuildBeacon column is confirmed in the shipped app.

| | Terminal notifications | Agent session monitors | BuildBeacon |
|---|---|---|---|
| Main job | Tell you something happened in a terminal | Show what coding agents are doing | Keep a record of runs: commands and agent sessions |
| What it covers | Commands; some terminals also report agent status | Usually coding agents, often many of them | Commands started with `beacon run`, plus Claude Code and Codex sessions |
| What you can check afterwards | Varies: from a single alert to command history with exit status | Varies: usually session status or conversation history | Command, directory, state, exit status when recorded, searchable log, timeline, error lines |
| "Needs your input" | Varies: none, password prompts, or agent-reported status | Usually hooks, logs or both; some let you answer in place | Claude Code and Codex requests reported by their hooks |
| Getting back | Varies: often the terminal's own tab, or a click action you set up | Commonly jumps to the session, some to the exact pane | Returns you to the terminal tab, or opens the folder or resume option when it cannot |

Do not claim: "only", "first", "no other tool keeps exit status", or "others guess when input is needed".

## Where competitors are better than BuildBeacon v1

1. **More agents.** Open Island, AgentPeek, Vibe Island and others cover many; v1 covers Claude Code and Codex.
2. **Answering in place.** NotchNook Pro, AgentPeek and several notch apps approve or answer from their UI. v1 sends you back to the terminal.
3. **No command prefix.** iTerm2, Warp and dschep/ntfy notice ordinary commands through shell or terminal integration. v1 needs `beacon run --` (or starting from the app).
4. **Usage, quota and cost.** Common in agent monitors; not in the v1 contract.
5. **Away from the Mac.** ntfy, Perch and NotchPal reach a phone; not in the v1 contract.
6. **Jump-back breadth.** Open Island, AgentPeek and Vibe Island document many terminals and editors. v1's coverage is not yet verified.
7. **Terminal-native fidelity.** iTerm2 and Warp already own the scrollback and session, with no wrapper.
8. **Maturity.** Many have releases and users; v1 is unreleased.
9. **Price and openness.** Several are free and open source. BuildBeacon's price and licence were not verified.
10. **Older systems.** terminal-notifier, iTerm2, Warp and some monitors list macOS 13 or earlier; BuildBeacon needs 14+.

Also note: by default the v1 code keeps 14 days of history and caps a log at 5 MB (`Settings.swift`), so "searchable log" should not be read as unlimited.
