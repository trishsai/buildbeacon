<p align="center">
  <a href="https://sleevetug.vercel.app"><img src="docs/screenshots/hero.jpg" alt="Walk away. It’ll tug your sleeve. The word tug written in glossy thread that runs into the notch of a pink laptop." width="100%"></a>
</p>

<p align="center">
  <a href="https://sleevetug.vercel.app">Website</a> &nbsp; <a href="https://github.com/trishsai/sleevetug/releases/latest">Download</a> &nbsp; <a href="https://sleevetug.vercel.app/docs.html">Docs</a> &nbsp; <a href="CHANGELOG.md">Changes</a> &nbsp; <a href="CONTRIBUTING.md">Contribute</a>
</p>

# Sleevetug

Sleevetug lives at the top of your Mac’s screen, in the Dynamic Island or around the notch, and watches your builds, tests and coding agents. When one of them needs you, it says which one and takes you back to it.

```sh
tug npm test
```

That’s the whole habit. The command runs exactly as before, in the same terminal, with the same colours, prompts and exit code. Claude Code and Codex report through their own hooks, so they need nothing in front.

It was called BuildBeacon for one release. [That version is still here](https://github.com/trishsai/sleevetug/tree/backup/buildbeacon-original).

## What it does

<img src="docs/screenshots/notch.webp" alt="The notch three times: a thread along its bottom edge while a run is going, a card with Allow once and Deny when an agent asks, and the full panel." width="100%">

- **Uses the island or the notch.** At rest it adds nothing. On a Mac with a Dynamic Island and macOS 27.3 or later, what’s running shows there as a Live Activity, and the island itself opens to ask when an agent is waiting. On a notched Mac it shows just under the notch. A card opens when a run has something to say. No notch or island? It sits in the menu bar. *The pictures here show the earlier design, from Alpha 2.*
- **Remembers what worked.** When a test breaks you get the commits and files that changed since it last passed, whether it’s flaky (the same code has done both), and how long it usually takes.
- **Catches you up.** Come back to your desk and one card says what finished, what broke and who’s waiting.
- **Lets you answer.** Allow once or deny an agent’s request from the top of the screen, with the whole request in front of you. Off until you turn it on.
- **Gives every run a key.** A Stream Deck plugin comes with it. Any phone, tablet or Steam Deck with a browser can show the same keys, and macro pads can use global shortcuts.
- **Takes a tug from anything.** `tug signal done --tool "Backup"` puts any script or tool in the same place.

<img src="docs/screenshots/app.webp" alt="Three views of the app: the panel with an agent’s request, a failed test with the three commits since it last passed, and the catch-up card." width="100%">

It only tells you what it knows. A process that goes quiet is still *running*. *Needs you* appears only when a tool says so itself. There are no percentages, just how long a run has taken and how long it usually takes. A finished agent turn is *your turn*, never “succeeded”.

No account, no server, no analytics.

## Install

macOS 14 or later, Apple silicon or Intel.

1. Download **Sleevetug.zip** from the [latest release](https://github.com/trishsai/sleevetug/releases/latest). To check it, run `shasum -a 256 -c Sleevetug.zip.sha256`.
2. Unzip it and move Sleevetug to Applications.
3. Open it once. This alpha isn’t notarised by Apple, so macOS will stop it. Go to System Settings, Privacy & Security, and choose **Open Anyway**. If you’d rather not, [build it yourself](#build-it).
4. In the welcome window, press **Install tug command**. It links `~/.local/bin/tug`, so that folder needs to be on your `PATH`.

If you used BuildBeacon, your records and settings are copied over the first time. The old folder isn’t touched.

## Use

```sh
tug npm test                              # run and record a command
tug why                                   # what broke, what changed since it passed, is it flaky
tug away                                  # what happened while you were out
tug next                                  # go back to the run that needs you most
tug list                                  # recent runs
tug stop <id>                             # stop a run and everything it started
tug saved add --deck "Unit tests" -- npm test
tug signal needs --tool "Printer" "Out of paper"
tug hooks install claude                  # or codex
```

Hooks go into the tool’s own settings file. Your other settings stay, a backup is written beside the file, and `tug hooks uninstall claude` removes exactly what was added. Codex also asks you to trust new hooks: type `/hooks` in Codex.

The [docs](https://sleevetug.vercel.app/docs.html) cover the panel’s keys, the deck and quiet hours.

## The deck

<img src="docs/screenshots/deck.webp" alt="The deck page on a tablet and a phone, with a key for each run and Allow and Deny keys for a waiting agent." width="100%">

Switch it on in Settings, Deck. For a Stream Deck, open `com.sleevetug.deck.streamDeckPlugin` from the release page. For a phone or tablet, allow devices on your network and scan the code. Allow and Deny need a hold, so a stray tap can’t answer for you, and only commands you mark can be started from a key.

The network option is plain HTTP with a private code. Use it on a network you trust. [Permissions and privacy](app/docs/PERMISSIONS.md) has the details.

## How it works

<img src="docs/architecture.svg" alt="Commands run with tug, agent hooks and tug signal all write run records to plain files. The app reads the files and shows them in the notch, the panel and on decks." width="100%">

There’s no daemon. `tug` writes the record even when the app is closed, and the app reads the files. More in [architecture](app/docs/ARCHITECTURE.md) and [integrations](app/docs/INTEGRATIONS.md).

> **Logs hold whatever your commands print, secrets included.** They stay in `~/Library/Application Support/Sleevetug`, readable only by your user account, for as long as you choose (14 days, 500 runs and 5 MB a log to begin with).

Sleevetug never asks for Screen Recording, Accessibility or Full Disk Access. It goes online only if you add your own AI key and ask for an explanation, and you read the exact text before it’s sent.

## What’s been tested

Alpha 2, on one Apple silicon MacBook with macOS 15, 26 December 2026.

| | |
|---|---|
| **Used for real** | Recording runs side by side. The notch, panel, records window, settings, welcome and catch-up in light and dark. Answering a waiting request. The deck page in a browser, including Allow and Deny |
| **Real agents, stand-in model** | Allow, Deny and time-out with Claude Code 2.1.358 and Codex 0.179.0 |
| **Automated** | 70 tests on the engine, hooks, deck server and history. The Stream Deck plugin passes Elgato’s validator and a test against a simulated Stream Deck |
| **Not tried yet** | A real Stream Deck, phone, tablet or Steam Deck. Notification banners, shortcuts firing, open at login, iTerm2 and editors, Intel Macs, macOS 14 |

Alpha 3 was checked on one MacBook Pro with a Dynamic Island, macOS 27.3.1, on 2 January 2027, with sample runs and clicks sent by a test program:

- The island’s compact view (waiting, and running with its clock) and expanded view, and a click on it opening the run.
- The card for a failure and for an approval. Allow once and Deny reached a stand-in agent that sends Claude Code’s hook messages.
- The panel, a run’s record, and the “…” menus on each.

Not checked for Alpha 3: a notched Mac, macOS older than 27.3, Intel, real Claude Code or Codex, the settings and welcome windows, and everything in the last row above.

Alpha 4 was checked on the same MacBook Pro the same day, with 91 automated tests and a stand-in agent that sends Claude Code’s hook messages:

- A waiting request opening the island, and Allow once and Deny from it reaching the agent. Allow once disabled for the first second.
- A request too long to show there offering Review, which opened it in the app. A second agent waiting its turn. A request answered in the terminal leaving the island.
- Made-up answer links doing nothing, and the card appearing when macOS refuses the Live Activity (forced in a test build).

Not checked for Alpha 4: a notched Mac, a Mac with neither notch nor island, macOS older than 27.3, Intel, a locked screen, Focus modes, VoiceOver, real Claude Code or Codex.

At rest it uses about 15 MB of memory and next to no processor time.

Known limits are in [architecture](app/docs/ARCHITECTURE.md#known-limits). The main one: agents don’t report the moment you approve something in the terminal, so *Needs you* stays until the approved tool finishes.

## Build it

Xcode or its command line tools with Swift 6. The app has no packages to install. The Dynamic Island’s Live Activity is only built with the macOS 27.3 SDK or later (Xcode 27.3); older ones build the app without it.

```sh
git clone https://github.com/trishsai/sleevetug.git && cd sleevetug
swift test --package-path app         # 81 tests
app/scripts/build-app.sh              # universal app, dist/Sleevetug.zip
app/scripts/demo-runs.sh              # a pass, a failure and one that keeps going
integrations/streamdeck/build.sh      # the Stream Deck plugin (needs Node)

cd site && npm install && npm run dev # the website, http://127.0.0.1:4180
```

| Folder | |
|---|---|
| `app/Sources/TugCore`, `TugDeck` | The engine, and the deck server |
| `app/Sources/tug`, `Sleevetug` | The command, and the app |
| `integrations/streamdeck` | Stream Deck plugin |
| `site` | The website: Three.js and plain HTML, bundled by esbuild |
| `demo` | Small projects that really pass, fail and keep going |
| `brand` | Icon, mark and colours |

`SLEEVETUG_HOME` points the app and `tug` at another folder, which is handy for trying things out.

## Licence

[MIT](LICENSE). The website’s fonts, Google Sans Flex and Google Sans Code, are under the SIL Open Font License ([1](site/public/fonts/sans-OFL.txt), [2](site/public/fonts/mono-OFL.txt)). Sleevetug isn’t affiliated with Apple, Anthropic, OpenAI, Elgato or Valve.
