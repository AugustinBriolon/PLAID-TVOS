#!/usr/bin/env bash
# Downloads the official VideoLAN VLCKit builds into Vendor/ (git-ignored): TVVLCKit for the Apple TV app,
# MobileVLCKit for the iPhone/iPad app. Same libVLC version on both. See ADR 0007.
set -euo pipefail

VERSION="3.7.3-319ed2c0-79128878"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$ROOT/Vendor"

# Checksums are the ones published in each kit's CocoaPods podspec.
fetch() {
  local kit="$1" sha256="$2"
  local archive="$VENDOR/$kit-${VERSION}.tar.xz"
  if [ -d "$VENDOR/$kit.xcframework" ]; then
    echo "$kit already present in $VENDOR"
    return
  fi
  mkdir -p "$VENDOR"
  # Resumes a partial download: the archives are large and connections drop.
  curl -fL -sS -C - --retry 5 -o "$archive" "https://download.videolan.org/cocoapods/prod/$kit-${VERSION}.tar.xz"
  echo "$sha256  $archive" | shasum -a 256 -c -
  tar -xJf "$archive" -C "$VENDOR" "$kit-binary/$kit.xcframework" "$kit-binary/COPYING.txt"
  mv "$VENDOR/$kit-binary/$kit.xcframework" "$VENDOR/"
  mv "$VENDOR/$kit-binary/COPYING.txt" "$VENDOR/$kit-COPYING.txt"
  rm -rf "$VENDOR/$kit-binary" "$archive"
  echo "$kit ${VERSION} installed in $VENDOR"
}

fetch TVVLCKit b5f90c226ed54d9dc1c03901c60dc7749b74a53caace2c3047e4c0b7a063e46c
fetch MobileVLCKit 0d04059906962ddc9a7bd1ebaa12e1f9ae85eb2466116a97a2f46886dd27a0a9
