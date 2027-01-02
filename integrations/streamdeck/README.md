# Sleevetug for Stream Deck

Keys for **Next**, **Run slot**, **Saved command**, **Allow once**, **Deny** and **Catch me up**. It talks only to the Sleevetug app on the same Mac, over loopback.

Needs Stream Deck 7.1 or later, macOS 14 or later, and Sleevetug with its deck switched on. Allow and Deny also need "Answer from the app" switched on.

```sh
./build.sh                                  # copy keyface.js, validate, pack to ../../dist
../../app/scripts/build-app.sh              # the test needs the built app
node --test test/plugin.test.mjs
```

Install by opening `dist/com.sleevetug.deck.streamDeckPlugin`.

This has been tested against a simulated Stream Deck (`test/plugin.test.mjs`), not on hardware and not inside the Stream Deck app. `bin/keyface.js` is a copy: edit `app/Sources/Sleevetug/Resources/deck/keyface.js`.

**Allow from a key.** A key cannot show a long command. If the whole request fits on the key, holding the key for 0.7 seconds allows it. Otherwise a press opens the run on the Mac so you can read it, and then a hold allows it. Deny needs a hold too. A tap never answers, and a request that only just appeared ignores the key for a moment.
