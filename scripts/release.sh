#!/bin/bash
# Builds and tests YarBar, pushes the code to GitHub and uploads the .dmg to a DRAFT release.
# Nobody else sees the draft until you publish it on GitHub. Needs git and gh (run: gh auth login).
#   bash scripts/release.sh --tested   uploads the .dmg you already built and tried, without rebuilding
#   bash scripts/release.sh            uses a public repository called yarbar
#   bash scripts/release.sh my-name    uses another name
set -euo pipefail
cd "$(dirname "$0")/.."
TESTED=0
if [ "${1:-}" = "--tested" ]; then TESTED=1; shift; fi
NAME="${1:-yarbar}"
VERSION="$(tr -d '[:space:]' < VERSION)"
TAG="v$VERSION"

for C in git gh python3; do
  command -v "$C" >/dev/null || { echo "$C is not installed."; exit 1; }
done
gh auth status --hostname github.com >/dev/null 2>&1 || { echo "Run this first: gh auth login"; exit 1; }
LOGIN="$(gh api user --jq .login)"
ID="$(gh api user --jq .id)"
REPO="$LOGIN/$NAME"

if [ "$TESTED" = 1 ]; then
  echo "== Checking the .dmg you tested"
  (cd dist && shasum -a 256 -c "YarBar-$VERSION.dmg.sha256")
else
  echo "== Building and testing"
  B="$(mktemp -d)"
  trap 'rm -rf "$B"' EXIT
  bash scripts/build-app.sh "$B"
  python3 tests/test_hook.py "$B/YarBar.app/Contents/MacOS/yarbar-hook"
  bash scripts/make-dmg.sh
fi

echo
echo "The code will be PUBLIC at https://github.com/$REPO"
echo "The $TAG release will stay a draft."
read -r -p "Continue? [y/N] " A
case "$A" in y|Y|yes) ;; *) echo "Stopped. Nothing was uploaded."; exit 0 ;; esac

echo "== Pushing the code"
[ -d .git ] || git init -q
git symbolic-ref HEAD refs/heads/main 2>/dev/null || true
# Use GitHub's private address, so your real email does not end up in public commits.
git config user.name "$LOGIN"
git config user.email "$ID+$LOGIN@users.noreply.github.com"
git add -A
git diff --cached --quiet || git commit -q -m "YarBar $VERSION"
if ! gh repo view "$REPO" >/dev/null 2>&1; then
  gh repo create "$REPO" --public --description "A ginger cat in the MacBook Touch Bar that shows what Claude Code is doing"
fi
git remote get-url origin >/dev/null 2>&1 || git remote add origin "https://github.com/$REPO.git"
git -c credential.helper= -c credential.helper='!gh auth git-credential' push -u origin main

echo "== Creating the draft release"
FILES=("dist/YarBar-$VERSION.dmg" "dist/YarBar-$VERSION.dmg.sha256")
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  if [ "$(gh release view "$TAG" --repo "$REPO" --json isDraft --jq .isDraft)" != true ]; then
    echo "$TAG is already published. Raise the number in VERSION for a new release."; exit 1
  fi
  gh release upload "$TAG" "${FILES[@]}" --repo "$REPO" --clobber
else
  gh release create "$TAG" "${FILES[@]}" --repo "$REPO" --draft --target main \
    --title "YarBar $TAG" --notes-file docs/RELEASE_NOTES.md
fi
echo
echo "Done: https://github.com/$REPO/releases"
