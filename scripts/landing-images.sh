#!/usr/bin/env bash
# Exports the landing page screenshots (backend/src/pages/landing.ts) from the raw 1.3 simulator captures:
# AVIF (quality 55: text stays sharp) plus a JPEG fallback at each width, and a 32 px "glow" JPEG for the blurred
# light behind each screen. Files are served for a year as immutable (site/public/_headers): when a picture changes,
# bump VERSION here and IMAGE_VERSION in landing.ts so browsers fetch the new files.
# Usage: scripts/landing-images.sh   (macOS: needs sips)
set -euo pipefail

VERSION=v2
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RAW="$ROOT/docs/release/screenshots/1.3/raw"
OUT="$ROOT/site/public/img/$VERSION"
TV_WIDTHS=(640 960 1280 1920)
PHONE_WIDTHS=(300 440 660 880)

rm -rf "$OUT" && mkdir -p "$OUT"

export_one() { # source name widths...
  local src="$RAW/$1.png" name="$2"; shift 2
  for w in "$@"; do
    sips -s format avif -s formatOptions 55 --resampleWidth "$w" "$src" --out "$OUT/$name-$w.avif" >/dev/null
    sips -s format jpeg -s formatOptions 78 --resampleWidth "$w" "$src" --out "$OUT/$name-$w.jpg" >/dev/null
  done
  sips -s format jpeg -s formatOptions 60 --resampleWidth 32 "$src" --out "$OUT/$name-glow.jpg" >/dev/null
}

export_one appletv/01-home tv-accueil "${TV_WIDTHS[@]}"
export_one appletv/02-saga tv-saga "${TV_WIDTHS[@]}"
export_one appletv/03-calendar tv-calendrier "${TV_WIDTHS[@]}"
export_one iphone/01-home iphone-accueil "${PHONE_WIDTHS[@]}"
export_one iphone/02-detail iphone-fiche "${PHONE_WIDTHS[@]}"
export_one iphone/05-malist iphone-ma-liste "${PHONE_WIDTHS[@]}"
export_one iphone/06-notifications iphone-notifications "${PHONE_WIDTHS[@]}"

du -sh "$OUT"
