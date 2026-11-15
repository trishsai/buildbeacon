# Contributing

Thanks for looking. BuildBeacon is an alpha, so small, focused changes are easiest to review. For anything large, open an issue first so we can agree on the shape.

## Ground rules

These are what make the product honest. A change that breaks one will not be merged.

1. **Never guess a state.** "Needs you" comes only from an agent's documented hook event. A command that stops printing is still *running*.
2. **Never invent progress.** No percentages unless a command reports one.
3. **Tell the truth about what happened.** A cancelled run says who cancelled it. A turn that finished is *your turn*, not *succeeded*.
4. **No private data sources.** Do not read other apps' databases, transcripts or UI as a foundation.
5. **No third-party packages** in the app or the CLI without a strong reason.

## Set up

You need macOS 14 or later and Xcode (or its command line tools) with Swift 6. Nothing else.

```sh
git clone https://github.com/trishsai/buildbeacon.git
cd buildbeacon
swift test --package-path app        # 35 tests
app/scripts/build-app.sh             # universal, ad-hoc signed app and dist/BuildBeacon.zip
app/scripts/demo-runs.sh             # three real runs: pass, fail, keep going
```

Open `app/Package.swift` in Xcode if you prefer. The app is in `app/Sources/BuildBeacon`, the engine in `app/Sources/BeaconCore` and the command in `app/Sources/beacon`.

Set `BUILDBEACON_HOME` to a scratch folder while developing so your own records stay untouched:

```sh
export BUILDBEACON_HOME="$(mktemp -d)"
```

## Driving the UI in tests

A build with `-Xswiftc -DBEACON_DRIVE` includes `Drive.swift`, which reads commands from the file named by `BEACON_DRIVE` and sends real clicks, keys and appearance changes to the app's own windows. It is how the screenshots and the demo video were made. It is compiled out of normal builds.

## Checks before you open a pull request

```sh
swift test --package-path app
node scripts/check-site.mjs          # local links and images on the website
```

If you change the interface, include a screenshot taken from the real app in light and dark. If you change a state, an integration or what is recorded, add a test and update [`app/docs`](app/docs).

## Website

`site/` is plain HTML, CSS and JavaScript with no build step. Serve it with `python3 -m http.server -d site 4173`. Keep it fast to load, readable on a phone, and calm under reduced motion.

## Style

Swift 5 language mode, no force unwraps on data that comes from outside the process, and comments that explain *why*. Be kind in reviews and issues.

By contributing you agree your work is released under the [MIT licence](LICENSE).
