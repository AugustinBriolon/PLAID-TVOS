#!/usr/bin/env bash
# Copies the Titan OS TV app (ADR 0085) to its hosted copy, served at plaidtv.com/titan (site/public/titan).
# Titan OS loads hosted pages only: this copy is the app. Usage: scripts/package-titanos.sh
set -euo pipefail
cd "$(dirname "$0")/.."

FILES=(index.html icon.png css js)
rm -rf site/public/titan
mkdir -p site/public/titan
(cd titanos && cp -R "${FILES[@]}" ../site/public/titan/)
echo "site/public/titan ($(du -sh site/public/titan | cut -f1))"
