#!/bin/bash
# Installs or updates NotesnookReminder: builds everything, signs in and starts the app.
# Run it again at any time. Finished steps are skipped or refreshed.
set -euo pipefail

REPO="https://github.com/tamling/NotesnookReminder.git"
HELPER_REPO="https://github.com/XDanielPaul/notesnook-mcp.git"
HELPER_COMMIT="c69a74c9fb8650b29656ffccd69942603b776f1b"
APP_PATH="/Applications/NotesnookReminder.app"
BASE="$HOME/Library/Application Support/NotesnookReminder"
# No spaces allowed here: the Notesnook build script cannot handle them.
HELPER="$HOME/.notesnook-reminder"
export NOTESNOOK_MCP_DIR="$BASE/profile"
export NOTESNOOK_MCP_KEYCHAIN_SERVICE="notesnook-reminder"
CONFIG="$NOTESNOOK_MCP_DIR/config.json"

fail() { echo "Error: $*" >&2; exit 1; }

# The Notesnook build can fail without an error, so check its results.
core_built() {
  local p="$HELPER/vendor/notesnook/packages"
  [ -f "$p/core/dist/types/index.d.ts" ] && [ -f "$p/core/dist/esm/index.js" ] && [ -f "$p/core/dist/cjs/index.js" ] &&
    [ -f "$p/crypto/dist/index.js" ] && [ -f "$p/logger/dist/index.js" ] && [ -d "$p/intl/dist" ] && [ -f "$p/sodium/dist/node.js" ]
}

build_app() { # source folder, output folder
  local app="$2/NotesnookReminder.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$1/App/Info.plist" "$app/Contents/Info.plist"
  cp "$1/App/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
  xcrun --sdk macosx swiftc -O -swift-version 5 -module-name NotesnookReminder \
    -target "$(uname -m)-apple-macos14.0" "$1"/App/*.swift -o "$app/Contents/MacOS/NotesnookReminder"
}

# Used by the release workflow: compile the app only, install nothing.
if [ "${1:-}" = "--build-only" ]; then
  build_app "$(cd "$(dirname "$0")" && pwd)" "${2:?Usage: install.sh --build-only <folder>}"
  exit 0
fi

SRC="$(cd "$(dirname "$0")" && pwd)"
if [ ! -f "$SRC/App/main.swift" ]; then
  # Started on its own: fetch the newest source and continue with its script, never with an outdated copy.
  xcrun --find git >/dev/null 2>&1 || fail "Xcode Command Line Tools are missing. Install them with: xcode-select --install"
  SRC="$BASE/source"
  mkdir -p "$BASE"
  if [ -d "$SRC/.git" ]; then git -C "$SRC" pull -q --ff-only; else git clone -q "$REPO" "$SRC"; fi
  exec bash "$SRC/install.sh"
fi

echo "NotesnookReminder $(sed -n '/CFBundleShortVersionString/{n;s/.*<string>\(.*\)<.*/\1/p;}' "$SRC/App/Info.plist")"
echo "1/5 Checking requirements ..."
xcrun --find swiftc >/dev/null 2>&1 || fail "Xcode Command Line Tools are missing. Install them with: xcode-select --install"
if ! command -v node >/dev/null; then
  command -v brew >/dev/null || fail "Node.js 26 or newer is missing. Get it from https://nodejs.org"
  brew install node
fi
[ "$(node -p 'process.versions.node.split(".")[0]')" -ge 26 ] || fail "Node.js 26 or newer is required (found: $(node -v)). Update it with: brew upgrade node"
NODE="$(command -v node)"
case "$HELPER" in *" "*) fail "The home folder path must not contain spaces: $HOME" ;; esac
mkdir -p "$BASE"
chmod 700 "$BASE"

pkill -x NotesnookReminder 2>/dev/null && sleep 2 || true

echo "2/5 Building the sync helper (takes a few minutes the first time) ..."
rm -rf "$BASE/helper" "$BASE"/.vendor-* # Build folder used up to v1.7.
[ -d "$HELPER/.git" ] || git clone -q "$HELPER_REPO" "$HELPER"
cd "$HELPER"
git cat-file -e "$HELPER_COMMIT^{commit}" 2>/dev/null || git fetch -q origin
git checkout -q "$HELPER_COMMIT"
cp "$SRC"/helper/reminder-*.ts src/
if ! core_built; then
  npm run vendor
  core_built || fail "The Notesnook core was not built. The messages above show why."
fi
[ "node_modules/.package-lock.json" -nt package-lock.json ] || npm ci --no-audit --no-fund
npm run build

echo "3/5 Building and installing the app ..."
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/NotesnookReminder.app"
build_app "$SRC" "$OUT"
{
  echo '#!/bin/bash'
  printf 'export NOTESNOOK_MCP_DIR=%q\n' "$NOTESNOOK_MCP_DIR"
  printf 'export NOTESNOOK_MCP_KEYCHAIN_SERVICE=%q\n' "$NOTESNOOK_MCP_KEYCHAIN_SERVICE"
  echo '# No log on disk. --use-system-ca trusts your own CA from the keychain.'
  printf 'exec %q --use-system-ca %q 2>/dev/null\n' "$NODE" "$HELPER/dist/reminder-server.js"
} > "$APP/Contents/Resources/helper.sh"
codesign --force --sign - "$APP"
rm -rf "$APP_PATH"
cp -R "$APP" "$APP_PATH"
cp "$SRC/install.sh" "$BASE/install.sh"

echo "4/5 Signing in ..."
SIGNED_IN=1
if grep -q '"email"' "$CONFIG" 2>/dev/null; then
  echo "Already signed in."
else
  HOSTS=()
  if [ ! -f "$CONFIG" ]; then
    SERVER="${SERVER:-}"
    while [[ "$SERVER" != https://?* ]]; do
      read -r -p "Notesnook server, starting with https:// : " SERVER || fail "No server address given."
    done
    SERVER="${SERVER%/}"
    HOSTS=(--api "$SERVER:5264" --auth "$SERVER:8264" --sse "$SERVER:7264" --monograph "$SERVER:6264")
  fi
  # The password is typed here and not stored.
  node --use-system-ca "$HELPER/dist/cli.js" login ${HOSTS[@]+"${HOSTS[@]}"} || SIGNED_IN=0
fi

echo "5/5 Starting the app ..."
open "$APP_PATH"
if [ "$SIGNED_IN" = 1 ]; then
  echo "Done. The app is running in the menu bar."
else
  echo "The app is installed, but signing in failed. Run this script again to retry."
  exit 1
fi
