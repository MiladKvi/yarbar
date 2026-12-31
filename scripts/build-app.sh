#!/bin/bash
# Builds YarBar.app into a folder.
#   bash scripts/build-app.sh OUTPUT_FOLDER            for this Mac's chip
#   UNIVERSAL=1 bash scripts/build-app.sh OUTPUT_FOLDER   for Intel and Apple silicon
set -euo pipefail
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
cd "$(dirname "$0")/.."
VERSION="$(tr -d '[:space:]' < VERSION)"
APP="$OUT/YarBar.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [ "${UNIVERSAL:-0}" = 1 ]; then ARCHS="arm64 x86_64"; else ARCHS="$(uname -m)"; fi
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
for A in $ARCHS; do
  T="$A-apple-macosx12.0"
  # Newer Apple tools ship Swift's back-compatibility libraries for Apple silicon only.
  # YarBar uses none of the features they add, so the Intel build leaves them out.
  EXTRA=""
  if [ "$A" = x86_64 ]; then EXTRA="-runtime-compatibility-version none"; fi
  xcrun swiftc -O -swift-version 5 -parse-as-library -target "$T" $EXTRA \
    Sources/Shared/*.swift Sources/App/*.swift -o "$TMP/YarBar-$A"
  xcrun swiftc -O -swift-version 5 -target "$T" $EXTRA \
    Sources/Shared/*.swift Sources/Hook/*.swift -o "$TMP/yarbar-hook-$A"
done
for N in YarBar yarbar-hook; do
  xcrun lipo -create "$TMP/$N"-* -output "$APP/Contents/MacOS/$N"
done

sed "s/@VERSION@/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

# Ad-hoc signature by default. Set SIGN_ID to a Developer ID to sign properly.
SIGN_ID="${SIGN_ID:--}"
codesign --force --options runtime --sign "$SIGN_ID" "$APP/Contents/MacOS/yarbar-hook"
codesign --force --options runtime --sign "$SIGN_ID" "$APP"
HAVE=" $(xcrun lipo -archs "$APP/Contents/MacOS/YarBar") "
for A in $ARCHS; do
  case "$HAVE" in *" $A "*) ;; *) echo "The app is missing $A."; exit 1 ;; esac
done
codesign --verify --strict "$APP"
echo "Built $APP ($VERSION, $ARCHS)"
