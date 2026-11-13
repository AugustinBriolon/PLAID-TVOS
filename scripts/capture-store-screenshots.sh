#!/usr/bin/env bash
# Captures App Store screenshots from a real Apple TV (1920x1080) using the Debug-only launch hooks
# (plaidDebugToken / Email / Tab / Section / Paywall / Title).
# Usage: PLAID_DEMO_TOKEN=... scripts/capture-store-screenshots.sh <device-udid> <Plaid.app (Debug)> <out-dir>
set -euo pipefail
DEVICE="$1"; APP="$2"; OUT="$3"
: "${PLAID_DEMO_TOKEN:?set PLAID_DEMO_TOKEN to a demo account session token}"
EMAIL="${PLAID_DEMO_EMAIL:-review@plaid-tv.app}"
BUNDLE="com.h6245.plaid"
mkdir -p "$OUT"

xcrun devicectl device install app --device "$DEVICE" "$APP" >/dev/null

shoot() { # name, settle-seconds
  sleep "$2"
  xcrun devicectl device capture screenshot --device "$DEVICE" --destination "$OUT/$1.png" >/dev/null
  echo "captured $1"
}
launch() { xcrun devicectl device process launch --device "$DEVICE" --terminate-existing "$@" >/dev/null; }
creds=(-plaidDebugToken "$PLAID_DEMO_TOKEN" -plaidDebugEmail "$EMAIL")

launch "$BUNDLE" -- "${creds[@]}" -plaidDebugTab home;                shoot 01-home 25
launch "$BUNDLE" -- "${creds[@]}" -plaidDebugTab movies;              shoot 02-films 22
launch "$BUNDLE" -- "${creds[@]}" -plaidDebugTab profiles;            shoot 05-profils 12
launch "$BUNDLE" -- "${creds[@]}" -plaidDebugTab settings -plaidDebugSection extensions; shoot 06-extensions 12
launch "$BUNDLE" -- "${creds[@]}" -plaidDebugTab settings -plaidDebugPaywall 1;          shoot 07-offres 12
launch "$BUNDLE" -- "${creds[@]}" -plaidDebugTab home -plaidDebugTitle movie:tt1254207;  shoot 03-fiche-film 30
launch "$BUNDLE" -- "${creds[@]}" -plaidDebugTab home -plaidDebugTitle movie:tt1727587;  shoot 04-fiche-film-2 30
