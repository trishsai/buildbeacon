# Demo projects

Small, real projects used to produce the screenshots and the demo video, and to try BuildBeacon without risking your own work. Copy one somewhere and run it with `beacon run`:

| Folder | What it does |
|---|---|
| `storefront` | A build script that succeeds. `beacon run -- npm run build` |
| `atlas-api` | A test suite with **one deliberately failing test** (a rounding bug, `2163 !== 2164`). `beacon run -- npm test` |
| `field-data` | A long-running Python script that prints a batch every second and a half. `beacon run -- python3 ingest.py 400` |
| `ledger` | A tiny CSV for trying a Claude Code approval request. Run `claude` there after `beacon hooks install claude`, and ask it to edit `totals.csv` |

The failure in `atlas-api` is the point of the demo. Do not fix it, and do not run these in CI.

Needs Node.js 20 or later for the two JavaScript projects and Python 3 for `field-data`.
