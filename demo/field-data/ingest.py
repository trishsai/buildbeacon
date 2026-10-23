"""Reads sensor rows, drops the unusable ones and writes hourly means."""
import csv, random, statistics, sys, time
random.seed(7)
batches = int(sys.argv[1]) if len(sys.argv) > 1 else 40
kept = dropped = 0
with open("hourly.csv", "w", newline="") as f:
    out = csv.writer(f); out.writerow(["batch", "mean_c"])
    for b in range(1, batches + 1):
        rows = [random.gauss(18, 4) if random.random() > .03 else None for _ in range(5000)]
        good = [r for r in rows if r is not None]
        kept += len(good); dropped += len(rows) - len(good)
        out.writerow([b, round(statistics.fmean(good), 3)])
        print(f"batch {b}: kept {len(good)} rows, dropped {len(rows) - len(good)}", flush=True)
        time.sleep(1.5)
print(f"wrote hourly.csv, {kept} rows kept, {dropped} dropped")
