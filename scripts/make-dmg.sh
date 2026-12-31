#!/bin/bash
# Builds dist/YarBar-VERSION.dmg with a universal app inside.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(tr -d '[:space:]' < VERSION)"
DMG="dist/YarBar-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p dist
UNIVERSAL=1 bash scripts/build-app.sh "$STAGE"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
# hdiutil is sometimes briefly busy, so try a few times.
for i in 1 2 3 4; do
  if hdiutil create -volname YarBar -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"; then break; fi
  [ "$i" = 4 ] && exit 1
  sleep 5
done
hdiutil verify "$DMG"
(cd dist && shasum -a 256 "YarBar-$VERSION.dmg" > "YarBar-$VERSION.dmg.sha256")
echo "Created $DMG"
