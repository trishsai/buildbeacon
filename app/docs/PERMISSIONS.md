# Permissions and privacy

| Permission | When | Status |
|---|---|---|
| Notifications | success, failure, needs you, your turn | implemented; delivery not verified live |
| Automation (Terminal / iTerm2) | first "Show Terminal tab" | Terminal tested live under the earlier name; the macOS prompt was not seen |
| Local Network | only if the deck is opened to other devices | macOS may ask; not seen in testing |
| Login item | "Launch at login" | implemented; not verified live |
| Keychain | your AI API key | implemented; not verified live |

No Accessibility, Screen Recording, Input Monitoring or Full Disk Access is requested. Hot keys, the idle timer
and lock notifications need none. Running a command in a protected folder from the app may make macOS ask.

## The deck

Off by default. Switched on, it listens on `127.0.0.1` only. A separate choice also listens on your network.

- Every API call needs a token in the `Authorization` header. This Mac's token is new on every start, written to
  `deck.json` (0600) and accepted only from loopback. Devices use a separate pairing token that you can revoke.
  Links carry the token after `#`, which browsers do not send to the server. The page keeps it in the browser's
  local storage; the link itself stays in the address bar and browser history, so treat it like a password.
- The `Host` header must be this Mac (against DNS rebinding); tokens are compared in constant time; repeated bad
  tokens are rate limited; requests are small and connections few; no CORS; a strict content security policy;
  actions need a same-origin JSON `POST`. Only private network addresses may connect from outside.
- Over the network only project names, titles and the request message are sent: never output, logs, environment or
  full paths. A request that had to be shortened for this cannot be allowed remotely, only denied.
- **Network traffic is plain HTTP.** Anyone who can watch your network can read it and take the pairing token,
  which lets them see that state, start saved commands marked for the deck, stop runs and answer approvals. Use it
  only on a network you trust, and revoke the pairing afterwards.
- Any program running as you can read `deck.json`, and could equally edit the records directly.

## Answering approvals

Off by default. A decision is tied to one request, used once, and written to a private file only the waiting hook
reads. See [INTEGRATIONS.md](INTEGRATIONS.md) for what each agent shows while it waits.

From the Dynamic Island the answer arrives as a `sleevetug://island/<token>/…` link, and macOS does not say which
program opened a link. The app accepts it only with the random token of the request the island is showing, and for
Allow once only after the first second and only if the whole request was on show. This stops stray and guessed links.
It is no barrier to software already running as you, which could write a decision file directly.

## Data on disk

Commands and their output can contain secrets. They stay in the Sleevetug folder (0700/0600), bounded by
retention, and are **not** redacted on disk. Redaction is applied before anything goes to an AI provider or the
network, and to agent prompt labels, tool summaries and signal messages. It is best effort, not a guarantee.

## Files written outside the store

Only on request: `~/.local/bin/tug` (a link; a foreign file is never replaced) and the agent hook config, with a
backup.

## Signing

Ad-hoc signed and not notarized. Gatekeeper blocks a downloaded copy until you allow it in
System Settings → Privacy & Security. Rebuilding changes the signature, so macOS may ask for permissions again.
