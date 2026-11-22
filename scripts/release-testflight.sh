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

xcodegen generate

xcodebuild archive \
  -project Plaid.xcodeproj -scheme "$SCHEME" \
  -destination "generic/platform=$PLATFORM" \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

asc xcode export \
  --archive-path "$ARCHIVE" --ipa-path "$IPA" \
  --xcodebuild-flag=-allowProvisioningUpdates

echo "Built $IPA (build $BUILD_NUMBER)"
[ "${1:-}" = "--no-upload" ] && exit 0

asc builds upload --app "$BUNDLE_ID" --ipa "$IPA" --wait
