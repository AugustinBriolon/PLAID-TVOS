#!/usr/bin/env bash
# Tells Bing (and through it ChatGPT search and Copilot), Yandex and other IndexNow engines that plaidtv.com pages
# changed, right after a Pages deploy (ADR 0087). Sends every URL of site/public/sitemap.xml, or only the ones given.
# Usage: scripts/indexnow-ping.sh [https://plaidtv.com/extensions/ ...]
set -euo pipefail
cd "$(dirname "$0")/../site/public"

key=$(ls | grep -E '^[0-9a-f]{32}\.txt$' | head -1 | sed 's/\.txt$//')
[[ -n "$key" ]] || { echo "No IndexNow key file in site/public (run: cd backend && node scripts/build-site.ts)" >&2; exit 1; }
if [[ $# -gt 0 ]]; then urls=("$@"); else
  urls=(); while IFS= read -r u; do urls+=("$u"); done < <(grep -oE '<loc>[^<]+</loc>' sitemap.xml | sed -E 's#</?loc>##g')
fi
list=$(printf '"%s",' "${urls[@]}"); list="[${list%,}]"

# The key file must already be live: IndexNow fetches it to check the claim.
curl -fsS -o /dev/null "https://plaidtv.com/${key}.txt" || { echo "https://plaidtv.com/${key}.txt is not live yet: deploy Pages first" >&2; exit 1; }
status=$(curl -sS -o /dev/null -w '%{http_code}' -X POST 'https://api.indexnow.org/indexnow' \
  -H 'Content-Type: application/json; charset=utf-8' \
  --data "{\"host\":\"plaidtv.com\",\"key\":\"${key}\",\"keyLocation\":\"https://plaidtv.com/${key}.txt\",\"urlList\":${list}}")
echo "IndexNow answered ${status} for ${#urls[@]} URL(s) (200 or 202: accepted)."
[[ "$status" == 200 || "$status" == 202 ]]
