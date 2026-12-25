#!/bin/bash
# Renders the list with sample data to PNG files. macOS only. Usage: bash tests/preview.sh <folder>
set -euo pipefail
OUT="${1:?Usage: preview.sh <folder>}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
APP="$OUT/Preview.app/Contents"
mkdir -p "$APP/MacOS" "$OUT/src"
cp "$HERE"/App/*.swift "$OUT/src/"
cp "$HERE/tests/preview.swift" "$OUT/src/main.swift"
sed -i '' -e 's/private(set) var/var/' -e 's/private func receive/func receive/' "$OUT/src/Model.swift"
sed -e 's/no.timoamling.notesnookreminder/no.timoamling.preview/' -e 's/<string>NotesnookReminder</<string>Preview</' "$HERE/App/Info.plist" > "$APP/Info.plist"
xcrun --sdk macosx swiftc -swift-version 5 -module-name Preview -target "$(uname -m)-apple-macos14.0" "$OUT"/src/*.swift -o "$APP/MacOS/Preview"
codesign --force --sign - "$OUT/Preview.app"
"$APP/MacOS/Preview" "$OUT"
