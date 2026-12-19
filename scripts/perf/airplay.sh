#!/usr/bin/env bash
# Times AirPlay video's start in a simulator: from the TV picked to the TV's player playing (the simulator's own
# AVPlayer stands for the TV). The film comes from scripts/perf/remote-film.py, 150 ms away, after 5 s of playback.
#
#   scripts/perf/airplay.sh <simulator id> <film.mkv> [runs=5]
set -euo pipefail
cd "$(dirname "$0")/../.."
SIM="$1"; FILM="$2"; RUNS="${3:-5}"; PORT=8772
OUT="${OUT:-$(mktemp -d)}"; mkdir -p "$OUT"
python3 scripts/perf/remote-film.py "$FILM" "$PORT" 150 & SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT
sleep 1
: > "$OUT/airplay.raw"
for run in $(seq 1 "$RUNS"); do
  SIMCTL_CHILD_PLAID_DEBUG_PLAY_URL="http://127.0.0.1:$PORT/film.mkv" SIMCTL_CHILD_PLAID_DEBUG_AIRPLAY_AFTER=5 \
  SIMCTL_CHILD_PLAID_DEBUG_AIRPLAY_VIDEO_HOST=127.0.0.1 \
    xcrun simctl launch --console-pty --terminate-running-process "$SIM" com.h6245.plaid > "$OUT/app.log" 2>&1 &
  for _ in $(seq 1 90); do grep -aq "PLAIDPERF|airplay" "$OUT/app.log" 2>/dev/null && break; sleep 1; done
  xcrun simctl terminate "$SIM" com.h6245.plaid 2>/dev/null || true
  grep -a "^PLAIDPERF|airplay" "$OUT/app.log" | tr -d '\r' | cut -d'|' -f3 | tee -a "$OUT/airplay.raw"
done
python3 -c "
import statistics
v=[float(l) for l in open('$OUT/airplay.raw') if l.strip()]
print(f'airplay video start: median {statistics.median(v):.0f} ms, worst {max(v):.0f} ms, runs {len(v)}')"
