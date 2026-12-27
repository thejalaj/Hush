#!/bin/bash
# Builds Hush.app, installs it in ~/Applications and opens it.
# With --no-launch it only builds and installs. Hush uses that to update itself, so keep it working.
set -euo pipefail
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Apple's command line tools are missing. Run:  xcode-select --install"
    echo "Then run this script again."
    exit 1
fi

APP="$HOME/Applications/Hush.app"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Building..."
mkdir -p "$WORK/Hush.app/Contents/MacOS"
cp Info.plist "$WORK/Hush.app/Contents/Info.plist"
xcrun swiftc -Osize -whole-module-optimization -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos13.0" \
    Sources/*.swift -o "$WORK/Hush.app/Contents/MacOS/Hush"
codesign --force --sign - "$WORK/Hush.app"

LAUNCH=yes
if [ "${1:-}" = "--no-launch" ]; then LAUNCH=no; fi
if [ "$LAUNCH" = yes ]; then pkill -x Hush 2>/dev/null || true; fi
mkdir -p "$HOME/Applications"
rm -rf "$APP"
mv "$WORK/Hush.app" "$APP"
# macOS treats every build as a new app, so clear the old microphone permission and ask again.
tccutil reset Microphone local.hush.micmute >/dev/null 2>&1 || true
if [ "$LAUNCH" = no ]; then exit 0; fi
open "$APP"
echo "Done. Hush is in your menu bar. Click it, or press Control-Option-M, to mute."
