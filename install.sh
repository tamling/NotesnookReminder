#!/bin/bash
# Builds the sync helper and the menu bar app, then installs the app to /Applications.
set -euo pipefail
cd "$(dirname "$0")"
HERE="$PWD"
source ./env.sh
REPO="https://github.com/XDanielPaul/notesnook-mcp.git"
COMMIT="c69a74c9fb8650b29656ffccd69942603b776f1b"

fail() { echo "Error: $*" >&2; exit 1; }
command -v node >/dev/null || fail "Node.js is missing. Install it with: brew install node"
[ "$(node -p 'process.versions.node.split(".")[0]')" -ge 26 ] || fail "Node.js 26 or newer is required (found: $(node -v)). Update it with: brew upgrade node"
xcrun --find swiftc >/dev/null 2>&1 || fail "Xcode Command Line Tools are missing. Install them with: xcode-select --install"
NODE="$(command -v node)"

pkill -x NotesnookReminder 2>/dev/null && sleep 2 || true

echo "1/3 Sync helper (takes a few minutes the first time) ..."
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
bash "$HERE/build-app.sh" "$OUT"
{
  echo '#!/bin/bash'
  printf 'export NOTESNOOK_MCP_DIR=%q\n' "$NOTESNOOK_MCP_DIR"
  printf 'export NOTESNOOK_MCP_KEYCHAIN_SERVICE=%q\n' "$NOTESNOOK_MCP_KEYCHAIN_SERVICE"
  echo '# No log on disk. --use-system-ca trusts your own CA from the keychain.'
  printf 'exec %q --use-system-ca %q 2>/dev/null\n' "$NODE" "$HELPER/dist/reminder-server.js"
} > "$APP/Contents/Resources/helper.sh"
codesign --force --sign - "$APP"

echo "3/3 Installing to /Applications ..."
rm -rf /Applications/NotesnookReminder.app
cp -R "$APP" /Applications/
cp "$HERE/login.sh" "$HERE/env.sh" "$BASE/"
open /Applications/NotesnookReminder.app
echo "Done. The app is running in the menu bar."
if [ ! -f "$NOTESNOOK_MCP_DIR/config.json" ]; then
  echo "Now sign in with: bash \"$HERE/login.sh\""
fi
