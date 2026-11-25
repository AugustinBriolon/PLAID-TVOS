#!/usr/bin/env bash
# Packages the Samsung TV app (ADR 0059): samsung/dist/Plaid-Samsung.wgt (unsigned) and the hosted copy served at
# plaid-tv.pages.dev/tv (site/public/tv). Usage: scripts/package-samsung.sh
set -euo pipefail
cd "$(dirname "$0")/.."

FILES=(config.xml index.html icon.png css js)
rm -rf samsung/dist site/public/tv
mkdir -p samsung/dist site/public/tv
(cd samsung && zip -qr -X dist/Plaid-Samsung.wgt "${FILES[@]}")
(cd samsung && cp -R "${FILES[@]}" ../site/public/tv/)
echo "samsung/dist/Plaid-Samsung.wgt ($(du -h samsung/dist/Plaid-Samsung.wgt | cut -f1)) and site/public/tv"
