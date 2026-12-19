#!/usr/bin/env bash
# Times the wait behind each feature of the app in a simulator and prints a table (median and worst of N runs).
#
#   scripts/perf/measure.sh <simulator id> [runs=5] [label]     # an iPhone or an Apple TV simulator
#   scripts/perf/measure.sh compare before.tsv after.tsv        # the before/after table
#
# The app must be a Debug build already installed on that simulator (PlaidMobile or Plaid scheme). The tour is
# `Sources/Services/PerfTour.swift`: each run is a fresh launch with an empty HTTP cache. Source lookups go to
# `scripts/perf/extension.py`, which answers after 300 ms: that delay is the extension's, not the app's.
# Playback start is libVLC's own probe on the film in the app's Documents (`cast-check.mkv`), iPhone only.
# Results: $OUT/<label>.tsv (feature, median ms, worst ms).
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${OUT:-$(mktemp -d)}"

if [ "${1:-}" = "compare" ]; then
  python3 - "$2" "$3" <<'PY'
import sys
def read(p): return {l.split("\t")[0]: l.rstrip("\n").split("\t")[1:] for l in open(p)}
b, a = read(sys.argv[1]), read(sys.argv[2])
print("| Feature | Before: median / worst (ms) | After: median / worst (ms) | Ratio |\n|---|---|---|---|")
for k in b:
    if k not in a: continue
    ratio = float(b[k][0]) / max(float(a[k][0]), 0.1)
    print(f"| {k} | {b[k][0]} / {b[k][1]} | {a[k][0]} / {a[k][1]} | {ratio:.1f}x |")
PY
  exit 0
fi

SIM="$1"; RUNS="${2:-5}"; LABEL="${3:-run}"
PORT=8771
python3 scripts/perf/extension.py "$PORT" 300 & EXT=$!
trap 'kill $EXT 2>/dev/null || true' EXIT
mkdir -p "$OUT"; : > "$OUT/$LABEL.raw"
for run in $(seq 1 "$RUNS"); do
  SIMCTL_CHILD_PLAID_DEBUG_PERF=1 SIMCTL_CHILD_PLAID_DEBUG_CALENDAR=1 \
  SIMCTL_CHILD_PLAID_DEBUG_PERF_EXTENSION="http://127.0.0.1:$PORT" \
    xcrun simctl launch --console-pty --terminate-running-process "$SIM" com.h6245.plaid > "$OUT/app.log" 2>&1 &
  for _ in $(seq 1 240); do grep -aq "PLAIDPERF|done" "$OUT/app.log" 2>/dev/null && break; sleep 1; done
  xcrun simctl terminate "$SIM" com.h6245.plaid 2>/dev/null || true
  grep -a "^PLAIDPERF|" "$OUT/app.log" | grep -v "|done|" | tr -d '\r' >> "$OUT/$LABEL.raw"
  # Playback start: from the film asked to its first moving second (iPhone app only).
  if xcrun simctl get_app_container "$SIM" com.h6245.plaid data >/dev/null 2>&1 &&
     [ -f "$(xcrun simctl get_app_container "$SIM" com.h6245.plaid data)/Documents/cast-check.mkv" ]; then
    SIMCTL_CHILD_PLAID_DEBUG_PLAY_URL=documents:cast-check.mkv \
      xcrun simctl launch --console-pty --terminate-running-process "$SIM" com.h6245.plaid > "$OUT/play.log" 2>&1 &
    for _ in $(seq 1 40); do grep -aq "\[probe\].*startup=" "$OUT/play.log" 2>/dev/null && break; sleep 1; done
    xcrun simctl terminate "$SIM" com.h6245.plaid 2>/dev/null || true
    grep -a -m1 "\[probe\].*startup=" "$OUT/play.log" | sed -E 's/.*startup=([0-9.]+)s.*/\1/' |
      awk '{ printf "PLAIDPERF|playback start (local file)|%.1f\n", $1 * 1000 }' >> "$OUT/$LABEL.raw"
  fi
done
python3 - "$OUT/$LABEL.raw" "$OUT/$LABEL.tsv" <<'PY'
import statistics, sys
rows = {}
for line in open(sys.argv[1]):
    _, name, ms = line.strip().split("|")
    rows.setdefault(name, []).append(float(ms))
with open(sys.argv[2], "w") as out:
    print("| Feature | Median (ms) | Worst (ms) | Runs |\n|---|---|---|---|")
    for name, values in rows.items():
        print(f"| {name} | {statistics.median(values):.0f} | {max(values):.0f} | {len(values)} |")
        out.write(f"{name}\t{statistics.median(values):.0f}\t{max(values):.0f}\n")
PY
echo "saved: $OUT/$LABEL.tsv"
