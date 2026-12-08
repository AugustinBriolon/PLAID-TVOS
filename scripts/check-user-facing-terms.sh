#!/usr/bin/env bash
# Fails when user-facing copy or the compiled app carries banned names (ADR 0026, ADR 0029).
# Usage: scripts/check-user-facing-terms.sh [path/to/Plaid.app]
# Without argument: scans Swift string literals. With an .app: also scans every binary in the bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

# Former product names: never anywhere, including symbols.
names='stremio|vortx|\bloge\b|enloge|cinemeta'
# Ecosystem vocabulary: never in user-facing sentences.
copy='add-?ons?\b|debrid|torrent'
# Internal identifiers that never reach the screen: storage keys, protocol fields.
allow='forKey|Key|environment\[|account:|service:|"addons"|matches\(#|"/api/|json\["'

hits=$(grep -rnE "\"[^\"]*\"" Sources TopShelf --include='*.swift' \
  | grep -iE "\"[^\"]*(${names}|${copy})[^\"]*\"" \
  | grep -vE "$allow" \
  | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' || true)  # doc comments quote examples, they never reach the screen
if [[ -n "$hits" ]]; then
  echo "Banned terms in Swift string literals:" >&2
  echo "$hits" >&2
  exit 1
fi

if [[ $# -ge 1 ]]; then
  binaries=()
  while IFS= read -r -d '' f; do
    file "$f" | grep -q 'Mach-O' && binaries+=("$f")
  done < <(find "$1" -type f -print0)
  name_hits=$(strings -a "${binaries[@]}" | grep -iE "$names" | grep -v '/Users/' || true)
  # Only sentences (contain a space) can be UI copy; mangled symbols and paths are skipped here.
  copy_hits=$(strings -a "${binaries[@]}" | grep -E ' ' | grep -iE "$copy" | grep -vE "$allow" | grep -vE '^_|[$]s|/Users/' || true)
  if [[ -n "$name_hits$copy_hits" ]]; then
    echo "Banned terms in compiled binaries:" >&2
    printf '%s\n%s\n' "$name_hits" "$copy_hits" | sed '/^$/d' | sort -u | head -40 >&2
    exit 1
  fi
fi
echo "OK: no banned terms."
