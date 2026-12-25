#!/bin/bash
# Baut Sync-Helfer und Menüleisten-App und legt die App nach /Applications.
set -euo pipefail
cd "$(dirname "$0")"
HERE="$PWD"
source ./env.sh
REPO="https://github.com/XDanielPaul/notesnook-mcp.git"
COMMIT="c69a74c9fb8650b29656ffccd69942603b776f1b"

fail() { echo "Fehler: $*" >&2; exit 1; }
command -v node >/dev/null || fail "Node.js fehlt. Installieren mit: brew install node"
[ "$(node -p 'process.versions.node.split(".")[0]')" -ge 26 ] || fail "Node.js 26 oder neuer nötig (gefunden: $(node -v)). Aktualisieren mit: brew upgrade node"
xcrun --find swiftc >/dev/null 2>&1 || fail "Xcode Command Line Tools fehlen. Installieren mit: xcode-select --install"
NODE="$(command -v node)"

pkill -x NotesnookReminder 2>/dev/null && sleep 2 || true

echo "1/3 Sync-Helfer (beim ersten Mal einige Minuten) ..."
mkdir -p "$BASE"
chmod 700 "$BASE"
if [ ! -d "$HELPER/.git" ]; then git clone -q "$REPO" "$HELPER"; fi
cd "$HELPER"
git cat-file -e "$COMMIT^{commit}" 2>/dev/null || git fetch -q origin
git checkout -q "$COMMIT"
cp "$HERE"/helper/reminder-*.ts src/
if [ ! -f "$BASE/.vendor-$COMMIT" ]; then
  npm run vendor
  npm ci --no-audit --no-fund
  touch "$BASE/.vendor-$COMMIT"
fi
npm run build

echo "2/3 App ..."
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/NotesnookReminder.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$HERE/App/Info.plist" "$APP/Contents/Info.plist"
{
  echo '#!/bin/bash'
  printf 'export NOTESNOOK_MCP_DIR=%q\n' "$NOTESNOOK_MCP_DIR"
  printf 'export NOTESNOOK_MCP_KEYCHAIN_SERVICE=%q\n' "$NOTESNOOK_MCP_KEYCHAIN_SERVICE"
  echo '# Kein Protokoll auf der Platte. --use-system-ca: vertraut deiner mkcert-CA aus dem Schlüsselbund.'
  printf 'exec %q --use-system-ca %q 2>/dev/null\n' "$NODE" "$HELPER/dist/reminder-server.js"
} > "$APP/Contents/Resources/helper.sh"
xcrun --sdk macosx swiftc -O -swift-version 5 -module-name NotesnookReminder \
  -target "$(uname -m)-apple-macos14.0" "$HERE"/App/*.swift -o "$APP/Contents/MacOS/NotesnookReminder"
codesign --force --sign - "$APP"

echo "3/3 Installiere nach /Applications ..."
rm -rf /Applications/NotesnookReminder.app
cp -R "$APP" /Applications/
if [ -f "$NOTESNOOK_MCP_DIR/config.json" ]; then
  open /Applications/NotesnookReminder.app
  echo "Fertig."
else
  echo "Fertig. Jetzt anmelden mit: bash \"$HERE/login.sh\""
fi
