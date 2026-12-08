#!/usr/bin/env bash
# Casts a film from the iPhone app in the simulator to a simulated Chromecast and prints the verdict (ADR 0060).
#
#   scripts/cast-sim/check.sh <profile> <film.mkv> [simulator id]
#
# Builds the Debug app, installs it, copies the film into its Documents, starts cast-sim.mjs with that profile, and
# runs the player's own cast path (`PLAID_DEBUG_PLAYER_CAST`): cast, pause, resume, jump, back to the phone.
# Use silent test films: the simulator plays the sound on this Mac before and after the cast.
# Exits 1 when a check failed. Logs: $OUT/sim.jsonl (the TV side) and $OUT/app.log (the phone side).
set -euo pipefail
cd "$(dirname "$0")/../.."
PROFILE="$1"; FILM="$2"
SIM="${3:-$(xcrun simctl list devices booted | grep -m1 -oE '[0-9A-F-]{36}')}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"
NAME="Plaid Sim"
: "${CHROME_PATH:?set CHROME_PATH to Chrome for Testing}"

if [ -z "${SKIP_BUILD:-}" ]; then
  xcodebuild -scheme PlaidMobile -destination "id=$SIM" -configuration Debug -derivedDataPath "$OUT/dd" build -quiet
  xcrun simctl install "$SIM" "$OUT/dd/Build/Products/Debug-iphonesimulator/PlaidMobile.app"
fi
DOC="$(xcrun simctl get_app_container "$SIM" com.h6245.plaid data)/Documents"
mkdir -p "$DOC" && cp "$FILM" "$DOC/cast-check.mkv"

node scripts/cast-sim/cast-sim.mjs --profile "$PROFILE" --name "$NAME" --log "$OUT/sim.jsonl" --seconds 150 > "$OUT/sim.out" &
SIM_PID=$!
sleep 4
SIMCTL_CHILD_PLAID_DEBUG_AIRPLAY_VIDEO=documents:cast-check.mkv SIMCTL_CHILD_PLAID_DEBUG_PLAYER_CAST="$NAME" \
  xcrun simctl launch --console-pty --terminate-running-process "$SIM" com.h6245.plaid > "$OUT/app.log" 2>&1 &
for _ in $(seq 1 150); do grep -aq "player DONE" "$OUT/app.log" 2>/dev/null && break; sleep 1; done
xcrun simctl terminate "$SIM" com.h6245.plaid || true
STATUS=0; wait "$SIM_PID" || STATUS=$?

echo "== phone ($OUT/app.log)"
grep -a "AIRPLAYVIDEO player\|AIRPLAYVIDEO REPORT" "$OUT/app.log" | sed 's/^.*AIRPLAYVIDEO //' | awk '!seen[$0]++' | cut -c1-220
echo "== simulated TV ($OUT/sim.jsonl)"
grep -v '"event":"status"' "$OUT/sim.jsonl" | cut -c1-260
exit "$STATUS"
