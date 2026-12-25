#!/bin/bash
# Only compiles the app. Used by install.sh and the release workflow. To install, run install.sh.
set -euo pipefail
OUT="${1:?Usage: build-app.sh <output folder>}"
case "$OUT" in /Applications*|"$HOME"/Applications*) echo "Error: to install the app, run install.sh" >&2; exit 1 ;; esac
HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$OUT/NotesnookReminder.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$HERE/App/Info.plist" "$APP/Contents/Info.plist"
cp "$HERE/App/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
xcrun --sdk macosx swiftc -O -swift-version 5 -module-name NotesnookReminder \
  -target "$(uname -m)-apple-macos14.0" "$HERE"/App/*.swift -o "$APP/Contents/MacOS/NotesnookReminder"
