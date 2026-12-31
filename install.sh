#!/bin/bash
# Build YarBar from source and install it. Usage:
#   bash install.sh              build, install the hooks and start
#   bash install.sh --check      find out why no session shows up (writes check.txt)
#   bash install.sh --uninstall  remove everything
set -euo pipefail
cd "$(dirname "$0")"

APP="$HOME/Applications/YarBar.app"
HOOK="$APP/Contents/MacOS/yarbar-hook"
DATA="$HOME/Library/Application Support/YarBar"
AGENT="$HOME/Library/LaunchAgents/ir.yarbar.app.plist"

if [ "${1:-}" = "--check" ]; then
  set +e
  S="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
  {
    echo "YarBar check, $(date)"
    echo "macOS: $(sw_vers -productVersion)"
    echo "App running: $(pgrep -x YarBar >/dev/null && echo yes || echo NO)"
    echo "Hook tool: $([ -x "$HOOK" ] && echo ok || echo MISSING)"
    echo "Hooks in settings.json: $(grep -c 'yarbar-hook.* event' "$S" 2>/dev/null | head -1) (expected 11)"
    echo "Hooks turned off: $(grep -Eq '"disableAllHooks" *: *true' "$S" 2>/dev/null && echo YES || echo no)"
    echo "claude command: $(zsh -lic 'command -v claude' 2>/dev/null | tail -1)"
    echo "claude version: $(zsh -lic 'claude --version' 2>/dev/null </dev/null | tail -1)"
    echo "Claude Code sessions active in the last day: $(find "$(dirname "$S")/projects" -name '*.jsonl' -mtime -1 2>/dev/null | wc -l | tr -d ' ')"
    echo "Any hook ever ran: $([ -e "$DATA/lock" ] && echo yes || echo NO)"
    echo "Sessions known to YarBar: $(ls "$DATA/sessions" 2>/dev/null | grep -c json)"
    echo "Plan limits received: $([ -e "$DATA/limits.json" ] && cat "$DATA/limits.json" || echo no)"
    if [ -x "$HOOK" ]; then "$HOOK" usage; fi
  } | tee check.txt
  if [ -x "$HOOK" ]; then
    echo '{"session_id":"yarbar-test","cwd":"/tmp/YarBar test","hook_event_name":"UserPromptSubmit"}' | "$HOOK" event
    [ -e "$DATA/sessions/yarbar-test.json" ] && R=ok || R=FAILED
    echo "Test event: $R (the cat should work for 6 seconds now)" | tee -a check.txt
    sleep 6
    echo '{"session_id":"yarbar-test","hook_event_name":"SessionEnd"}' | "$HOOK" event
  fi
  exit 0
fi

if [ "${1:-}" = "--uninstall" ]; then
  if [ -x "$HOOK" ]; then "$HOOK" uninstall; fi
  pkill -x YarBar || true
  rm -f "$AGENT"
  rm -rf "$APP" "$DATA"
  echo "YarBar removed."
  exit 0
fi

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple Command Line Tools are missing. An installer window will open; when it finishes, run this again."
  xcode-select --install || true
  exit 1
fi

echo "Building..."
B="$(mktemp -d)"
trap 'rm -rf "$B"' EXIT
bash scripts/build-app.sh "$B"

pkill -x YarBar || true
mkdir -p "$HOME/Applications"
rm -rf "$APP"
ditto "$B/YarBar.app" "$APP"

"$HOOK" install "$HOOK"

# Remember where claude is, then read the plan limits once.
mkdir -p "$DATA"
command -v claude > "$DATA/claude-path" || true
"$HOOK" usage || true

rm -f "$AGENT"   # older versions used this; the menu now has Start at Login
sleep 1
open "$APP"
echo "Done. Click the cat in the menu bar and choose Preview All States."
