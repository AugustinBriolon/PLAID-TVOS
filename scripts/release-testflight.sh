#!/usr/bin/env bash
# Archive Plaid, export an App Store Connect IPA and upload it to TestFlight (ADR 0022).
# Usage: scripts/release-testflight.sh [--no-upload]    (PLATFORM=iOS for the iPhone and iPad app; tvOS by default)
set -euo pipefail

cd "$(dirname "$0")/.."

BUNDLE_ID="com.h6245.plaid"
BUILD_NUMBER="$(date +%Y%m%d%H%M)" # unique and increasing, as App Store Connect requires
ARTIFACTS=".asc/artifacts"
PLATFORM="${PLATFORM:-tvOS}"
case "$PLATFORM" in
  tvOS) SCHEME=Plaid; VENDOR=TVVLCKit ;;
  iOS) SCHEME=PlaidMobile; VENDOR=MobileVLCKit ;;
  *) echo "PLATFORM must be tvOS or iOS" >&2; exit 1 ;;
esac
ARCHIVE="$ARTIFACTS/Plaid-$PLATFORM.xcarchive"
IPA="$ARTIFACTS/Plaid-$PLATFORM.ipa"

[ -d "Vendor/$VENDOR.xcframework" ] || { echo "Run ./scripts/fetch-vlckit.sh first" >&2; exit 1; }

mkdir -p "$ARTIFACTS"
rm -rf "$ARCHIVE" "$IPA"

# TMDB's terms forbid keeping its data longer than six months: the spelling list shipped in the app (ADR 0070) is
# rebuilt before that (docs/release/iphone-1.3-review-notes.md, « Open with TMDB »).
INDEX_AGE_DAYS=$(( ( $(date +%s) - $(git log -1 --format=%ct -- Sources/Resources/SearchIndex.tsv) ) / 86400 ))
if [ "$INDEX_AGE_DAYS" -gt 150 ]; then
  echo "WARNING: SearchIndex.tsv is $INDEX_AGE_DAYS days old; rebuild it: python3 -I scripts/search-index/build.py" >&2
fi

xcodegen generate

# Cloud signing with the App Store Connect API key asc already uses (.asc/config.json, git-ignored): an Apple ID
# signed in to Xcode expires every few weeks and the export then fails with "No Accounts". No key: Xcode's account.
SIGNING_FLAGS=(-allowProvisioningUpdates)
if [ -f .asc/config.json ]; then
  read -r KEY_ID ISSUER_ID KEY_PATH < <(python3 -c 'import json; c = json.load(open(".asc/config.json")); print(c.get("key_id", ""), c.get("issuer_id", ""), c.get("private_key_path", ""))')
  if [ -n "$KEY_ID" ] && [ -n "$ISSUER_ID" ] && [ -f "$KEY_PATH" ]; then
    SIGNING_FLAGS+=(-authenticationKeyPath "$KEY_PATH" -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER_ID")
  fi
fi

xcodebuild archive \
  -project Plaid.xcodeproj -scheme "$SCHEME" \
  -destination "generic/platform=$PLATFORM" \
  -archivePath "$ARCHIVE" \
  "${SIGNING_FLAGS[@]}" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

EXPORT_FLAGS=()
for flag in "${SIGNING_FLAGS[@]}"; do EXPORT_FLAGS+=("--xcodebuild-flag=$flag"); done
asc xcode export \
  --archive-path "$ARCHIVE" --ipa-path "$IPA" \
  "${EXPORT_FLAGS[@]}"

echo "Built $IPA (build $BUILD_NUMBER)"
[ "${1:-}" = "--no-upload" ] && exit 0

asc builds upload --app "$BUNDLE_ID" --ipa "$IPA" --wait
